require "uri"

module Extraction
  # Full text for one entry (ADR-0012): robots.txt, the page through SafeHTTP, paywall signals,
  # Readability, the sanitizer, stored on the shared entry. The worker and the reader frame both
  # claim the entry first (ADR-0007), so it is never extracted twice at once. No transaction is open
  # during the fetches (ADR-0005); every write holds only while the claim does.
  module Pipeline
    Log = ::Log.for("hedgerow.extraction")

    LOCK     = 2.minutes  # ADR-0007: covers robots.txt, the page (30 s at most) and the extraction
    RETRY    = 30.minutes # × attempts: the "not before" of a retry
    ATTEMPTS = 3          # the third failure that may pass gives `failed`
    SHORT    = 1000       # ADR-0012: `auto` extracts feed content under this many characters of text
    HTML     = {"text/html", "application/xhtml+xml"}
    HTTP     = %r{\Ahttps?://}i
    # SafeHTTP errors that the same request would meet again: no retry.
    PERMANENT = {"too-large", "bad-url", "blocked", "redirects"}
    # Extractions inside readers' requests at once in one process, each on another host.
    READER_SLOTS = 4

    # A robots.txt that disallows a URL the fetch was about to request.
    class Disallowed < Exception
    end

    # The hosts of the extractions running inside readers' requests in this process.
    @@reader_hosts = Set(String).new

    # Whether an entry should be extracted for subscriptions with *modes* (`full_text` values).
    def self.wanted?(url : String?, text_length : Int32, modes : Enumerable(String)) : Bool
      return false unless url && url.matches?(HTTP)
      modes.includes?("always") || (modes.includes?("auto") && text_length < SHORT)
    end

    # Pending entries the worker may extract now, as {id, url}: see `Feeds::Queries.pending_entries`.
    def self.pending(now : Time, limit : Int32) : Array({Int64, String})
      Feeds::Queries.pending_entries(now, limit).map { |(id, url)| {id, url || ""} }
    end

    # The claim of ADR-0007: its lease while this caller owns the entry, nil when the entry is not
    # pending, waits for a retry, or someone else holds it. Whole milliseconds, which both databases
    # store exactly, so a later write can tell whether the claim still holds.
    def self.claim(id : Int64, now : Time = Time.utc) : Time?
      lease = Time.unix_ms((now + LOCK).to_unix_ms)
      lease if Feeds::Entry.filter(pk: id, extraction_status: "pending", extraction_locked_until__lte: now)
                 .update(extraction_locked_until: lease) == 1
    end

    # Claims and extracts entry *id* within *deadline*. Returns what happened (see `process`), nil
    # when the claim was not won. *reader*: inside a reader's request (see `run_for_reader`).
    def self.run(id : Int64, deadline : Time::Instant, reader : Bool = false) : String?
      lease = claim(id) || return
      entry = Feeds::Entry.get(pk: id) || return
      process(entry, lease, deadline, reader)
    end

    # `run` for the reader's frame and "Load full text": at most READER_SLOTS at once in this
    # process and one per host, so no account can make Hedgerow fetch more at once than that
    # (Phase 2.2 review). A request waits for its turn for up to half its time; nil, without a
    # claim, after that: the reader shows the entry as being loaded, and the worker or a later
    # request extracts it.
    # ponytail: per process, polled; one host may still see the worker and a reader's request at once.
    def self.run_for_reader(entry : Feeds::Entry, deadline : Time::Instant) : String?
      host = (URI.parse(entry.url.to_s).host rescue nil).to_s.downcase
      give_up = Time.instant + (deadline - Time.instant) / 2
      # No fiber switch between the check and the add: fibers share one thread here.
      until @@reader_hosts.size < READER_SLOTS && @@reader_hosts.add?(host)
        return if Time.instant >= give_up
        sleep 50.milliseconds
      end
      begin
        run(entry.id!.to_i64, deadline, reader: true)
      ensure
        @@reader_hosts.delete(host)
      end
    end

    # Robots (before every request, redirects too) and the page share *deadline* (ADR-0009).
    # Returns the status stored, `retry` when the site failed for now (the third time stores
    # `failed`), or `pending` when a reader's request ran out of time and left the entry to the worker.
    def self.process(entry : Feeds::Entry, lease : Time, deadline : Time::Instant, reader : Bool = false) : String
      Hedgerow::Checkpoint.reach(:extraction_claimed)
      url = entry.url
      return finish(entry, lease, "failed") unless url && url.matches?(HTTP)

      robots = ->(uri : URI) { raise Disallowed.new(uri.to_s) unless Robots.allowed?(uri.to_s, deadline); nil }
      result = Fetching::SafeHTTP.get(url, deadline, before_hop: robots)
      final = result.url.to_s
      case result.status
      when 401, 402, 403 then return finish(entry, lease, "paywalled")
      when 429, 500..599 then return retry(entry, lease, Fetching::Worker.retry_after(result, Time.utc))
      when 200..299
      else return finish(entry, lease, "failed")
      end
      type = result.headers["Content-Type"]?.try(&.split(';').first.strip.downcase)
      return finish(entry, lease, "failed") unless type.nil? || type.empty? || HTML.includes?(type)

      html = result.text
      return finish(entry, lease, "paywalled") if Paywall.declared?(html)
      article = Readability.extract(html, final) || return finish(entry, lease, "failed")
      clean = Fetching::Sanitizer.clean(article.html, final)
      # ADR-0012's 200 characters hold for what is stored, not only for what Readability found.
      return finish(entry, lease, "failed") if Fetching::Sanitizer.text(clean).size < Readability::MIN_TEXT
      finish(entry, lease, "ok", clean)
    rescue Disallowed
      finish(entry, lease, "blocked")
    rescue error : Fetching::SafeHTTP::Error
      if PERMANENT.includes?(error.kind)
        finish(entry, lease, "failed")
      elsif reader && error.kind == "timeout"
        release(entry, lease) # the worker's 30 s may be enough: no attempt used
      else
        retry(entry, lease) # robots.txt or the page unreachable now, a timeout: try again later
      end
    rescue Fetching::Sanitizer::Refused
      finish(entry, lease, "failed")
    rescue error
      Log.error(exception: error) { "entry #{entry.id}: extraction failed" }
      retry(entry, lease) # counted, so the same error ends in `failed`, not in a fetch every 2 min
    end

    # Re-checks the newest pending and unextracted entries of *feed_id* after a subscription's
    # `full_text` changed: they become pending, or stop waiting, by every subscriber's setting.
    # ponytail: the newest 50 only; older entries keep their state and "Load full text" reaches them.
    def self.requalify(feed_id : Int64) : Nil
      modes = Feeds::Subscription.filter(feed_id: feed_id).pluck(:full_text).map(&.[0].as(String))
      Feeds::Entry.filter(feed_id: feed_id, extraction_status__in: %w(none pending), extracted_html__isnull: true)
        .order("-published_at", "-id").limit(50).each do |entry|
        wanted = wanted?(entry.url, Fetching::Sanitizer.text(entry.content_html || "").size, modes)
        from, to = wanted ? {"none", "pending"} : {"pending", "none"}
        next unless entry.extraction_status == from
        Feeds::Entry.filter(pk: entry.pk, extraction_status: from).update(extraction_status: to, extraction_attempts: 0)
      end
    end

    # A network error, timeout, 429 or 5xx: one more attempt in 30 min × attempts, or later when the
    # site's Retry-After says so (ADR-0007).
    private def self.retry(entry : Feeds::Entry, lease : Time, after : Time? = nil) : String
      attempts = entry.extraction_attempts!.to_i + 1
      if attempts >= ATTEMPTS
        finish(entry, lease, "failed")
      else
        now = Time.utc
        wait = now + RETRY * attempts
        wait = {wait, after}.max.clamp(..now + Fetching::Worker::MAX_DELAY) if after
        held(entry, lease).update(extraction_attempts: attempts, extraction_locked_until: wait)
      end
      "retry"
    end

    # Gives the claim back unchanged, for the worker's next pass.
    private def self.release(entry : Feeds::Entry, lease : Time) : String
      held(entry, lease).update(extraction_locked_until: Feeds::Feed::EPOCH)
      "pending"
    end

    # The outcome. Paywalled and blocked pages keep no text (ADR-0012). A failure keeps the text an
    # earlier extraction stored: the entry stays `ok` with it (ADR-0007: shown until replaced).
    private def self.finish(entry : Feeds::Entry, lease : Time, status : String, html : String? = nil) : String
      html ||= entry.extracted_html unless status.in?("paywalled", "blocked")
      status = "ok" if status == "failed" && html
      held(entry, lease).update(extraction_status: status, extracted_html: html, extracted_at: Time.utc,
        extraction_attempts: 0, extraction_locked_until: Feeds::Feed::EPOCH)
      status
    end

    # The entry while this claim holds; a write after the lease expired and was taken over does nothing.
    private def self.held(entry : Feeds::Entry, lease : Time)
      Feeds::Entry.filter(pk: entry.pk, extraction_locked_until: lease)
    end
  end
end
