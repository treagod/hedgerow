require "http/headers"
require "uri"

module Fetching
  # Fetches due feeds from the schedule in the `feeds` table (ADR-0007) and stores the outcome
  # (ADR-0008). Runs inline in the web process or as `bin/manage worker`.
  class Worker
    Log = ::Log.for("hedgerow.worker")

    TICK          = 10.seconds
    BATCH         = 20
    LOCK          = 5.minutes
    DEADLINE      = 30.seconds # ADR-0009, in the worker
    MAX_DELAY     = 24.hours
    CLEANUP_AFTER = 10.minutes
    CLEANUP_EVERY = 24.hours

    # Starts the loop in a fiber of this process unless `HEDGEROW_WORKER=external`, and returns it
    # so the process can stop it when it shuts down.
    def self.start(settings : Hedgerow::Settings = Hedgerow.settings) : Worker?
      return if settings.worker == "external"

      worker = new
      spawn(name: "hedgerow-worker") { worker.run }
      worker
    end

    @stopping = false
    @wake = Channel(Nil).new(1)
    @stopped = Channel(Nil).new(1)

    def initialize(@concurrency : Int32 = Hedgerow.settings.fetch_concurrency, @deadline : Time::Span = DEADLINE)
    end

    # Ticks every 10 s until `stop`: due feeds, then pending full texts (ADR-0012).
    def run : Nil
      Log.info { "Fetching due feeds every #{TICK.total_seconds.to_i} s in this process" }
      cleanup_at = Time.instant + CLEANUP_AFTER
      until @stopping
        logged("tick") { tick }
        logged("extraction") { extract } unless @stopping
        if !@stopping && Time.instant >= cleanup_at
          logged("cleanup") { Maintenance::Cleanup.run }
          cleanup_at = Time.instant + CLEANUP_EVERY
        end
        select
        when @wake.receive
        when timeout(TICK)
        end
      end
    ensure
      @stopped.send(nil)
    end

    # Claims nothing more and lets the fetches in flight finish, so no lock is left behind. True
    # when the loop has ended within *wait*.
    def stop(wait : Time::Span = @deadline + 5.seconds) : Bool
      @stopping = true
      select
      when @wake.send(nil)
      else
      end
      select
      when @stopped.receive then true
      when timeout(wait) then false
      end
    end

    # Fetches the due feeds once and returns the ids it selected. Feeds of one host go to one fiber,
    # one after the other, so a host never sees two requests at a time; at most `@concurrency`
    # hosts are fetched at once. Each feed is claimed right before its own fetch.
    def tick(now : Time = Time.utc) : Array(Int64)
      due = Feeds::Queries.due_feeds(now, BATCH)
      by_host(due) { |id| logged("feed #{id}") { fetch(id) }; true }
      due.map(&.[0])
    end

    # Extracts the pending entries once, as `tick` fetches feeds: one host at a time, each entry
    # claimed right before its own robots.txt and page (ADR-0007, ADR-0012). Returns the ids selected.
    # The pass claims nothing new after one deadline, and a host that failed for now (`retry`) gets
    # no more requests in it, so a slow site cannot hold up the next tick for long (Phase 2.2 review).
    def extract(now : Time = Time.utc) : Array(Int64)
      pending = Extraction::Pipeline.pending(now, BATCH)
      by_host(pending, stop_at: Time.instant + @deadline) do |id|
        outcome = nil
        logged("entry #{id}") { outcome = Extraction::Pipeline.run(id, Time.instant + @deadline) }
        outcome != "retry"
      end
      pending.map(&.[0])
    end

    # Items of one host go to one fiber, one after the other; at most `@concurrency` hosts at once.
    # A host's items stop when *work* answers false, and all of them at *stop_at*.
    private def by_host(items : Array({Int64, String}), stop_at : Time::Instant? = nil, &work : Int64 -> Bool) : Nil
      groups = items.group_by { |(_, url)| (URI.parse(url).host rescue nil).to_s.downcase }.values
      queue = Channel(Array({Int64, String})).new(groups.size)
      groups.each { |group| queue.send(group) }
      queue.close

      done = Channel(Nil).new
      fibers = {@concurrency, groups.size}.min
      fibers.times do
        spawn do
          while group = queue.receive?
            group.each do |(id, _)|
              break if @stopping || stop_at.try { |at| Time.instant >= at }
              break unless work.call(id)
            end
          end
        ensure
          done.send(nil)
        end
      end
      fibers.times { done.receive }
    end

    # The claim of ADR-0007: its lease (the `locked_until` it set) when this worker owns the feed
    # until it releases it or the lease expires; nil when another worker took it, it is no longer
    # due, or nobody follows it any more.
    def self.claim(id : Int64, now : Time = Time.utc) : Time?
      lease = lease(now)
      lease if Feeds::Queries.claim(id, now, lease)
    end

    # The `locked_until` of a claim made at *now*, in whole milliseconds: both databases store it
    # exactly, so a later write can tell whether the claim still holds.
    def self.lease(now : Time) : Time
      Time.unix_ms((now + LOCK).to_unix_ms)
    end

    # Fetches a *feed* claimed with *lease*, stores the outcome by the table of ADR-0008 and
    # releases the claim. A worker whose lease expired and was taken over writes nothing. No
    # transaction is open during the fetch (ADR-0005).
    def self.process(feed : Feeds::Feed, lease : Time, deadline : Time::Instant) : Nil
      headers = HTTP::Headers.new
      feed.etag.try { |etag| headers["If-None-Match"] = etag }
      feed.last_modified.try { |date| headers["If-Modified-Since"] = date }
      result = SafeHTTP.get(feed.url!, deadline, headers)
      now = Time.utc
      case result.status
      when 304
        succeeded(feed, lease, now, nil)
      when 200 # another 2xx is no feed document (ADR-0008: 200 with a parsable feed, or 304)
        parsed = FeedParser.parse(result.text, result.url)
        Hedgerow::DB::Dialect.retry_busy { Feeds::Ingest.store(feed, parsed, now, lease) }
        succeeded(feed, lease, now, result)
      when 410
        failed(feed, lease, now, "gone", deactivate: true)
      else
        failed(feed, lease, now, "http-#{result.status}", retry_after(result, now))
      end
    rescue Feeds::Ingest::LeaseLost
      Log.info { "feed #{feed.pk}: the claim expired and another worker took it, result dropped" }
    rescue error : SafeHTTP::Error
      failed(feed, lease, Time.utc, error.kind)
    rescue FeedParser::NotAFeed
      failed(feed, lease, Time.utc, "not-a-feed")
    end

    # ETag and Last-Modified of a response, for the next conditional GET (ADR-0008).
    def self.validators(headers : HTTP::Headers) : {String?, String?}
      {headers["ETag"]?, headers["Last-Modified"]?}.map { |value| value if value && value.size <= 255 }
    end

    # `base × 2^failures`, at most 24 h, plus up to 10 % jitter (ADR-0008).
    def self.backoff(failures : Int32, base : Time::Span = Hedgerow.settings.fetch_interval_minutes.minutes) : Time::Span
      delay = {base * 2.0 ** {failures, 16}.min, MAX_DELAY}.min
      delay + delay * Random.rand(0.0..0.1)
    end

    private def fetch(id : Int64) : Nil
      lease = Worker.claim(id) || return
      feed = Feeds::Feed.get(pk: id) || return
      Worker.process(feed, lease, Time.instant + @deadline)
    end

    private def logged(what : String, &) : Nil
      yield
    rescue error
      Log.error(exception: error) { "#{what} failed" }
    end

    private def self.succeeded(feed : Feeds::Feed, lease : Time, now : Time, result : SafeHTTP::Result?) : Nil
      values = {
        "active" => true, "failure_count" => 0, "last_error" => nil, "last_fetched_at" => now,
        "last_success_at" => now, "next_fetch_at" => now + Hedgerow.settings.fetch_interval_minutes.minutes,
        "locked_until" => Feeds::Feed::EPOCH, "updated_at" => now,
      } of String => Marten::DB::Field::Any
      values["etag"], values["last_modified"] = validators(result.headers) if result
      return unless Feeds::Feed.filter(pk: feed.pk, locked_until: lease).update(values) == 1
      move(feed, result) if result
    end

    # A chain that starts with a permanent redirect moves the feed, unless another feed has the new
    # key (ADR-0008). Its own statement after the outcome is stored: a feed that takes the key in
    # between makes only the move fail, and the next fetch tries again.
    private def self.move(feed : Feeds::Feed, result : SafeHTTP::Result) : Nil
      return unless result.redirects.first?.try(&.status).in?(301, 308)
      url = Feeds::FeedURL.normalize(result.url.to_s) || return
      key = Feeds::FeedURL.key(url)
      return if url == feed.url || (key != feed.url_key && Feeds::Feed.filter(url_key: key).exists?)

      Hedgerow::Checkpoint.reach(:feed_moving)
      feed.update_columns(url: url, url_key: key)
    rescue error
      Log.warn(exception: error) { "feed #{feed.pk}: not moved to #{url}" }
    end

    private def self.failed(feed : Feeds::Feed, lease : Time, now : Time, error : String, retry_after : Time? = nil, deactivate = false) : Nil
      failures = feed.failure_count!.to_i + 1
      next_at = now + backoff(failures)
      next_at = {next_at, retry_after}.max.clamp(..now + MAX_DELAY) if retry_after
      # A gone feed fetched again in vain keeps the date it went gone ("This feed is gone (since …)").
      fetched_at = feed.active? ? now : feed.last_fetched_at
      Feeds::Feed.filter(pk: feed.pk, locked_until: lease).update(failure_count: failures, last_error: error,
        last_fetched_at: fetched_at, next_fetch_at: next_at, locked_until: Feeds::Feed::EPOCH,
        active: feed.active? && !deactivate, updated_at: now)
    end

    # `Retry-After` of a 429 or 503, in seconds or as an HTTP date.
    def self.retry_after(result : SafeHTTP::Result, now : Time) : Time?
      return unless result.status.in?(429, 503)

      value = result.headers["Retry-After"]?.try(&.strip) || return
      if seconds = value.to_i?
        now + seconds.clamp(0, nil).seconds
      else
        HTTP.parse_time(value)
      end
    end
  end
end
