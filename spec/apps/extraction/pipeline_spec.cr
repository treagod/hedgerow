require "../../spec_helper"
require "http/server"

private alias Pipeline = Extraction::Pipeline

private ARTICLE = "pleached and staked like a woven fence"

private def deadline : Time::Instant
  Time.instant + 5.seconds
end

# A pending entry; with a reader's row unless *reader* is false (the worker extracts only entries
# someone has a row for).
private def entry(feed : Feeds::Feed, url : String?, guid = "e-#{Random::Secure.hex(4)}", reader = true, **values) : Feeds::Entry
  created = SpecFeeds.entry(feed, guid, **{url: url, extraction_status: "pending", content_html: "<p>Summary only.</p>"}.merge(values))
  if reader
    SpecFeeds.user_entry(Accounts::User.get(email: "reader@example.test") || SpecAccounts.create_user("reader@example.test"), created)
  end
  created
end

# A server that answers each path with *routes*' {status, headers, body}, and 404 otherwise;
# returns it, its port and the paths it was asked for.
private def routed_server(routes : Hash(String, {Int32, Hash(String, String), String})) : {HTTP::Server, Int32, Array(String)}
  paths = [] of String
  server = HTTP::Server.new do |context|
    paths << context.request.path
    status, headers, body = routes[context.request.path]? || {404, {} of String => String, ""}
    context.response.status_code = status
    headers.each { |name, value| context.response.headers[name] = value }
    context.response.print body
  end
  port = server.bind_tcp("127.0.0.1", 0).port
  spawn { server.listen }
  Fiber.yield
  Fetching::SafeHTTP.allow_loopback_for_specs!(port)
  {server, port, paths}
end

private HTML_PAGE = {"Content-Type" => "text/html; charset=utf-8"}

private def reload(entry : Feeds::Entry) : Feeds::Entry
  Feeds::Entry.get!(pk: entry.pk)
end

# An RSS item with a link, its description holding *text* as one paragraph.
private def item(guid : String, link : String, text : String) : String
  %(<item><guid isPermaLink="false">#{guid}</guid><title>#{guid}</title><link>#{link}</link>) +
    %(<pubDate>#{HTTP.format_time(Time.utc(2026, 11, 1))}</pubDate><description>#{HTML.escape("<p>#{text}</p>")}</description></item>)
end

private def ingest(feed : Feeds::Feed, items : String) : Nil
  Feeds::Ingest.store(feed, SpecFeeds.rss(items))
end

# A server for one robots.txt status and pages that answer the article; returns it, its port and
# the paths it was asked for.
private def robots_server(robots_status : Int32) : {HTTP::Server, Int32, Array(String)}
  paths = [] of String
  article = File.read("spec/fixtures/fulltext/article.html")
  server = HTTP::Server.new do |context|
    paths << context.request.path
    if context.request.path == "/robots.txt"
      context.response.status_code = robots_status
    else
      context.response.content_type = "text/html; charset=utf-8"
      context.response.print article
    end
  end
  port = server.bind_tcp("127.0.0.1", 0).port
  spawn { server.listen }
  Fiber.yield
  {server, port, paths}
end

private def frame(browser : Browser, entry : Feeds::Entry) : String
  browser.get("/entries/#{entry.id}/full-text?next=/all/entries/#{entry.id}", headers: {"Turbo-Frame" => "full_text_#{entry.id}"}).content
end

describe Extraction::Pipeline do
  describe "which entries ingest marks pending (ADR-0012)" do
    it "extracts a summary-only entry under auto and not a full one: the 1,000-character rule" do
      SpecFeeds.with_fixtures do |server|
        feed = SpecFeeds.feed(server.url("/feeds/fulltext.xml"))
        SpecFeeds.subscribe(SpecAccounts.create_user("a@example.test"), feed)
        ingest(feed, item("short", server.url("/fulltext/article.html"), "x" * 999) +
                     item("long", server.url("/fulltext/article.html?long"), "x" * 1000))
        Feeds::Entry.get!(guid: "short").extraction_status.should eq "pending"
        Feeds::Entry.get!(guid: "long").extraction_status.should eq "none"

        Fetching::Worker.new.extract.size.should eq 1
        short = Feeds::Entry.get!(guid: "short")
        short.extraction_status.should eq "ok"
        short.extracted_html.not_nil!.should contain ARTICLE
        server.request_count("/fulltext/article.html").should eq 1
      end
    end

    it "extracts a full entry under always, nothing under never, and follows any subscriber that wants it" do
      feed = SpecFeeds.feed("https://news.example/feed.xml")
      always = SpecFeeds.subscribe(SpecAccounts.create_user("a@example.test"), feed, full_text: "always")
      ingest(feed, item("long", "https://news.example/long", "x" * 2000))
      Feeds::Entry.get!(guid: "long").extraction_status.should eq "pending"

      always.update!(full_text: "never")
      ingest(feed, item("short", "https://news.example/short", "x"))
      Feeds::Entry.get!(guid: "short").extraction_status.should eq "none"

      SpecFeeds.subscribe(SpecAccounts.create_user("b@example.test"), feed) # auto
      ingest(feed, item("short-2", "https://news.example/short-2", "x"))
      Feeds::Entry.get!(guid: "short-2").extraction_status.should eq "pending"
    end

    it "marks nothing without an http(s) link" do
      feed = SpecFeeds.feed("https://news.example/feed.xml")
      SpecFeeds.subscribe(SpecAccounts.create_user("a@example.test"), feed, full_text: "always")
      ingest(feed, %(<item><guid isPermaLink="false">no-link</guid><title>No link</title><description>x</description></item>))
      Feeds::Entry.get!(guid: "no-link").extraction_status.should eq "none"
    end

    it "counts a new feed's first subscriber, added after its entries are written" do
      SpecFeeds.with_fixtures do |server|
        user = SpecAccounts.create_user("a@example.test")
        subscription = Feeds::Subscribe.call(user, server.url("/feeds/fulltext.xml")).as(Feeds::Subscription)
        subscription.full_text.should eq "auto"
        entries = Feeds::Entry.filter(feed_id: subscription.feed_id).to_h { |e| {e.guid!, e.extraction_status!} }
        entries["fulltext-full"].should eq "pending"
        entries["fulltext-long"].should eq "none" # the feed sends over 1,000 characters
      end
    end
  end

  describe "the pipeline" do
    it "stores sanitized HTML" do
      SpecFeeds.with_fixtures do |server|
        url = server.url("/fulltext/article.html")
        e = entry(SpecFeeds.feed(server.url("/feeds/fulltext.xml")), url)
        Pipeline.run(e.id!.to_i64, deadline).should eq "ok"
        e = reload(e)
        e.extraction_status.should eq "ok"
        e.extraction_attempts.should eq 0
        e.extracted_at.not_nil!.should be_close(Time.utc, 5.seconds)
        html = e.extracted_html.not_nil!
        html.should contain ARTICLE
        html.should_not contain "fulltext-fixture-script"
        html.should_not contain "onclick"
        html.should_not contain "Related posts"
        Fetching::Sanitizer.clean(html, url).should eq html # already what the sanitizer stores
      end
    end

    it "gives blocked when robots.txt disallows the page, and fetches no page" do
      SpecFeeds.with_fixtures do |server|
        e = entry(SpecFeeds.feed(server.url("/feeds/fulltext.xml")), server.url("/fulltext/blocked/article.html"),
          extracted_html: "<p>Old text.</p>")
        Pipeline.run(e.id!.to_i64, deadline)
        e = reload(e)
        e.extraction_status.should eq "blocked"
        e.extracted_html.should be_nil
        server.request_count("/fulltext/blocked/article.html").should eq 0
      end
    end

    it "asks robots.txt of the host a redirect led to" do
      SpecFeeds.with_fixtures do |server|
        Fetching::SafeHTTP.resolver = ->(host : String) { host.in?("a.test", "b.test") ? ["127.0.0.1"] : [] of String }
        feed = SpecFeeds.feed("http://a.test:#{server.port}/feeds/fulltext.xml")
        to_blocked = entry(feed, "http://a.test:#{server.port}/redirect/302?to=http://b.test:#{server.port}/fulltext/blocked/article.html")
        to_open = entry(feed, "http://a.test:#{server.port}/redirect/302?to=http://b.test:#{server.port}/fulltext/article.html")
        Pipeline.run(to_blocked.id!.to_i64, deadline)
        Pipeline.run(to_open.id!.to_i64, deadline)
        reload(to_blocked).extraction_status.should eq "blocked"
        reload(to_open).extraction_status.should eq "ok"
        Marten.cache.read("robots:http://b.test:#{server.port}").should_not be_nil
        server.request_count("/fulltext/blocked/article.html").should eq 0 # asked before the request
      end
    end

    it "asks robots.txt before every hop of a redirect chain, and requests none it disallows" do
      article = File.read("spec/fixtures/fulltext/article.html")
      server, port, paths = routed_server({
        "/robots.txt" => {200, {} of String => String, "User-agent: *\nDisallow: /hop\n"},
        "/start"      => {302, {"Location" => "/hop"}, ""},
        "/hop"        => {302, {"Location" => "/end"}, ""},
        "/end"        => {200, HTML_PAGE, article},
      })
      e = entry(SpecFeeds.feed("http://127.0.0.1:#{port}/feed.xml"), "http://127.0.0.1:#{port}/start")
      Pipeline.run(e.id!.to_i64, deadline).should eq "blocked"
      reload(e).extracted_html.should be_nil
      paths.should eq ["/robots.txt", "/start"]
    ensure
      server.try &.close
    end

    it "retries when robots.txt cannot be read, without fetching the page" do
      server, port, paths = robots_server(503)
      Fetching::SafeHTTP.allow_loopback_for_specs!(port)
      e = entry(SpecFeeds.feed("http://127.0.0.1:#{port}/feed.xml"), "http://127.0.0.1:#{port}/article")
      Pipeline.run(e.id!.to_i64, deadline)
      e = reload(e)
      e.extraction_status.should eq "pending"
      e.extraction_attempts.should eq 1
      e.extraction_locked_until.not_nil!.should be_close(Time.utc + 30.minutes, 1.minute)
      paths.should eq ["/robots.txt"]
    ensure
      server.try &.close
    end

    it "gives paywalled for 401, 402 and 403, and stores no text" do
      SpecFeeds.with_fixtures do |server|
        feed = SpecFeeds.feed(server.url("/feeds/fulltext.xml"))
        {401, 402, 403}.each do |status|
          e = entry(feed, server.url("/status/#{status}?file=fulltext/article.html"), extracted_html: "<p>Old text.</p>")
          Pipeline.run(e.id!.to_i64, deadline)
          e = reload(e)
          e.extraction_status.should eq "paywalled"
          e.extracted_html.should be_nil
        end
      end
    end

    it "gives paywalled for a page whose JSON-LD says it is not free, though its HTML holds the article" do
      SpecFeeds.with_fixtures do |server|
        File.read("spec/fixtures/fulltext/paywalled.html").should contain ARTICLE
        feed = SpecFeeds.feed(server.url("/feeds/fulltext.xml"))
        e = entry(feed, server.url("/fulltext/paywalled.html"))
        Pipeline.run(e.id!.to_i64, deadline)
        e = reload(e)
        e.extraction_status.should eq "paywalled"
        e.extracted_html.should be_nil

        # Re-extracted after the page became paywalled: the stored text goes.
        before = entry(feed, server.url("/fulltext/paywalled.html"), extracted_html: "<p>#{ARTICLE}</p>")
        Pipeline.run(before.id!.to_i64, deadline)
        reload(before).extracted_html.should be_nil
      end
    end

    it "gives failed when under 200 characters are left after sanitizing" do
      # Readability counts the text inside <math>; the sanitizer drops <math> with its content.
      text = "A sentence that Readability reads as part of the article. " * 6
      page = %(<html><head><title>Math</title></head><body><article><h1>Math</h1><p>A short note before it.</p>) +
             %(<p><math><mi>#{text}</mi></math></p><p><math><mi>#{text}</mi></math></p></article></body></html>)
      Extraction::Readability.extract(page, "http://127.0.0.1/").not_nil!.text_length.should be >= 200
      server, port, _ = routed_server({"/math" => {200, HTML_PAGE, page}})
      e = entry(SpecFeeds.feed("http://127.0.0.1:#{port}/feed.xml"), "http://127.0.0.1:#{port}/math")
      Pipeline.run(e.id!.to_i64, deadline).should eq "failed"
      reload(e).extracted_html.should be_nil
    ensure
      server.try &.close
    end

    it "gives failed at once for what the same request would meet again: too large, a bad URL, a refused address, a redirect loop" do
      Fetching::SafeHTTP.resolver = ->(host : String) { host == "private.test" ? ["10.0.0.5"] : [] of String }
      server, port, _ = routed_server({
        "/large" => {200, HTML_PAGE, "<p>#{"x" * (Fetching::SafeHTTP::FEED_BYTES + 1)}</p>"},
        "/loop"  => {302, {"Location" => "/loop"}, ""},
        "/bad"   => {302, {"Location" => "http://127.0.0.1:99999999999/"}, ""},
      })
      feed = SpecFeeds.feed("http://127.0.0.1:#{port}/feed.xml")
      ["http://127.0.0.1:#{port}/large", "http://127.0.0.1:#{port}/bad", "http://private.test/article", "http://127.0.0.1:#{port}/loop"].each do |url|
        e = entry(feed, url)
        Pipeline.run(e.id!.to_i64, deadline).should eq("failed"), url
        reload(e).extraction_attempts.should eq 0
      end
    ensure
      server.try &.close
    end

    it "waits as long as Retry-After asks when that is longer than 30 min × attempts" do
      SpecFeeds.with_fixtures do |server|
        e = entry(SpecFeeds.feed(server.url("/feeds/fulltext.xml")), server.url("/retry-after?status=503&seconds=7200"))
        Pipeline.run(e.id!.to_i64, deadline).should eq "retry"
        reload(e).extraction_locked_until.not_nil!.should be_close(Time.utc + 2.hours, 1.minute)
      end
    end

    it "counts an unexpected error as an attempt instead of fetching the page again every 2 minutes" do
      SpecFeeds.with_fixtures do |server|
        user = SpecAccounts.create_user("a@example.test")
        feed = SpecFeeds.feed(server.url("/feeds/fulltext.xml"))
        e = entry(feed, server.url("/fulltext/article.html"))
        SpecFeeds.user_entry(user, e)
        SpecInterleave.at(:extraction_claimed) { raise "a bug in the extraction" }
        Fetching::Worker.new.extract.should eq [e.id]
        after = reload(e)
        after.extraction_status.should eq "pending"
        after.extraction_attempts.should eq 1
        after.extraction_locked_until.not_nil!.should be_close(Time.utc + 30.minutes, 1.minute)

        # The reader's frame answers the frame, not an error page.
        Feeds::Entry.filter(pk: e.pk).update(extraction_locked_until: Time.utc - 1.second)
        response = Browser.new.sign_in_as(user).get("/entries/#{e.id}/full-text", headers: {"Turbo-Frame" => "full_text_#{e.id}"})
        response.status.should eq 200
        response.content.should contain %(<turbo-frame id="full_text_#{e.id}")
        reload(e).extraction_attempts.should eq 2
      end
    end

    it "gives failed for under 200 characters, a page that is no HTML, a 404 and no link" do
      SpecFeeds.with_fixtures do |server|
        feed = SpecFeeds.feed(server.url("/feeds/fulltext.xml"))
        [server.url("/fulltext/short.html"), server.url("/feeds/rss2.xml"), server.url("/status/404"), nil].each do |url|
          e = entry(feed, url)
          Pipeline.run(e.id!.to_i64, deadline)
          e = reload(e)
          e.extraction_status.should eq("failed"), "#{url}: #{e.extraction_status}"
          e.extracted_html.should be_nil
        end
      end
    end

    it "keeps the text of an earlier extraction when a later one fails" do
      SpecFeeds.with_fixtures do |server|
        e = entry(SpecFeeds.feed(server.url("/feeds/fulltext.xml")), server.url("/fulltext/short.html"), extracted_html: "<p>Old text.</p>")
        Pipeline.run(e.id!.to_i64, deadline)
        e = reload(e)
        e.extraction_status.should eq "ok"
        e.extracted_html.should eq "<p>Old text.</p>"
      end
    end

    it "adds an attempt for a 5xx or a timeout, waits 30 min × attempts, and the third failure gives failed" do
      SpecFeeds.with_fixtures do |server|
        feed = SpecFeeds.feed(server.url("/feeds/fulltext.xml"))
        e = entry(feed, server.url("/status/503"))
        {1 => 30.minutes, 2 => 60.minutes}.each do |attempts, wait|
          Pipeline.run(e.id!.to_i64, deadline).should eq "retry"
          after = reload(e)
          after.extraction_status.should eq "pending"
          after.extraction_attempts.should eq attempts
          after.extraction_locked_until.not_nil!.should be_close(Time.utc + wait, 1.minute)
          Pipeline.claim(e.id!.to_i64).should be_nil # not before then
          Feeds::Entry.filter(pk: e.pk).update(extraction_locked_until: Time.utc - 1.second)
        end
        Pipeline.run(e.id!.to_i64, deadline)
        reload(e).extraction_status.should eq "failed"

        slow = entry(feed, server.url("/slow?ms=2000"))
        Fetching::Worker.new(deadline: 300.milliseconds).extract
        slow = reload(slow)
        slow.extraction_status.should eq "pending"
        slow.extraction_attempts.should eq 1
        slow.extraction_locked_until.not_nil!.should be_close(Time.utc + 30.minutes, 1.minute)
      end
    end

    it "writes nothing once its claim expired and another caller took the entry" do
      SpecFeeds.with_fixtures do |server|
        e = entry(SpecFeeds.feed(server.url("/feeds/fulltext.xml")), server.url("/fulltext/article.html"))
        lease = Pipeline.claim(e.id!.to_i64).not_nil!
        Feeds::Entry.filter(pk: e.pk).update(extraction_locked_until: lease + 1.minute) # taken over
        Pipeline.process(reload(e), lease, deadline)
        reload(e).extraction_status.should eq "pending"
      end
    end
  end

  describe "the claim (ADR-0007)" do
    it "fetches once for two users" do
      SpecFeeds.with_fixtures do |server|
        feed = SpecFeeds.feed(server.url("/feeds/fulltext.xml"))
        users = %w(a b).map { |name| SpecAccounts.create_user("#{name}@example.test").tap { |u| SpecFeeds.subscribe(u, feed) } }
        e = entry(feed, server.url("/fulltext/article.html"))
        users.each { |user| SpecFeeds.user_entry(user, e) }
        Fetching::Worker.new.extract
        Fetching::Worker.new.extract.should be_empty
        server.request_count("/fulltext/article.html").should eq 1
        users.each do |user|
          Browser.new.sign_in_as(user).get("/all/entries/#{e.id}").content.should contain ARTICLE
        end
      end
    end

    it "sends one request at a time to a host in the worker" do
      SpecFeeds.with_fixtures do |server|
        Fetching::SafeHTTP.resolver = ->(host : String) { host.in?("a.test", "b.test") ? ["127.0.0.1"] : [] of String }
        feed = SpecFeeds.feed(server.url("/feeds/fulltext.xml"))
        %w(a b).each { |host| 3.times { |n| entry(feed, "http://#{host}.test:#{server.port}/slow?ms=200&n=#{n}") } }
        Fetching::Worker.new(concurrency: 4).extract.size.should eq 6
        server.max_concurrency_for_host("a.test:#{server.port}").should eq 1
        server.max_concurrency_for_host("b.test:#{server.port}").should eq 1
        server.max_concurrency_for("/slow").should eq 2 # the two hosts in parallel
      end
    end

    it "lets exactly one of the worker and the lazy frame extract; the frame that lost shows the entry is being loaded" do
      SpecFeeds.with_fixtures do |server|
        user = SpecAccounts.create_user("a@example.test")
        feed = SpecFeeds.feed(server.url("/feeds/fulltext.xml"))
        SpecFeeds.subscribe(user, feed)
        browser = Browser.new.sign_in_as(user)

        # The frame asks while the worker holds the claim.
        first = entry(feed, server.url("/fulltext/article.html"))
        SpecFeeds.user_entry(user, first)
        answer = ""
        SpecInterleave.at(:extraction_claimed) { answer = frame(browser, first) if answer.empty? }
        Fetching::Worker.new.extract.should eq [first.id]
        answer.should contain "Full text is being loaded"
        answer.should contain %(data-state="pending")
        answer.should contain %(href="/entries/#{first.id}/full-text?next=)
        answer.strip.should start_with %(<turbo-frame id="full_text_#{first.id}" class="app-full-text">) # no src: it does not load itself again
        reload(first).extraction_status.should eq "ok"
        server.request_count("/fulltext/article.html").should eq 1

        # The worker runs while the frame holds it: it does not even select the entry.
        second = entry(feed, server.url("/fulltext/article.html?second"))
        SpecFeeds.user_entry(user, second)
        selected = [0_i64]
        SpecInterleave.at(:extraction_claimed) { selected = Fetching::Worker.new.extract if selected == [0_i64] }
        frame(browser, second).should contain ARTICLE
        selected.should be_empty
        server.request_count("/fulltext/article.html").should eq 2
      end
    end

    it "selects pending entries through an index on both databases, in its order, without a sort" do
      sql, args = Feeds::Queries::PENDING_ENTRIES, [Time.utc, Fetching::Worker::BATCH]
      Hedgerow::DB::Dialect.full_scan?(sql, args, bound: "extraction_status").should be_false, Hedgerow::DB::Dialect.plan(sql, args)
      Hedgerow::DB::Dialect.plan(sql, args).should_not match(/Sort|TEMP B-TREE/)
      Hedgerow::DB::Dialect.full_scan?("SELECT id FROM entries WHERE extraction_attempts = ?", [1], bound: "extraction_status").should be_true
    end

    it "extracts in the worker only entries someone has a row for" do
      SpecFeeds.with_fixtures do |server|
        feed = SpecFeeds.feed(server.url("/feeds/fulltext.xml"))
        nobody = entry(feed, server.url("/fulltext/article.html?nobody"), reader: false)
        someone = entry(feed, server.url("/fulltext/article.html?someone"))
        Fetching::Worker.new.extract.should eq [someone.id]
        reload(nobody).extraction_status.should eq "pending" # a reader who opens it still gets it
      end
    end

    it "sends a host that failed for now no more requests in the pass, and claims nothing after one deadline" do
      SpecFeeds.with_fixtures do |server|
        feed = SpecFeeds.feed(server.url("/feeds/fulltext.xml"))
        3.times { |n| entry(feed, server.url("/status/503?n=#{n}")) }
        Fetching::Worker.new.extract.size.should eq 3
        server.request_count("/status/503").should eq 1

        Fetching::SafeHTTP.resolver = ->(host : String) { host == "slow.test" ? ["127.0.0.1"] : [] of String }
        5.times { |n| entry(feed, "http://slow.test:#{server.port}/slow?ms=150&n=#{n}") }
        Fetching::Worker.new(deadline: 300.milliseconds).extract
        server.request_count("/slow").should be <= 3
      end
    end

    it "gives the worker 30 s for robots.txt and the page together" do
      Fetching::Worker::DEADLINE.should eq 30.seconds
      Pipeline::LOCK.should eq 2.minutes
    end
  end

  describe "a content change (ADR-0007)" do
    it "makes a qualifying entry pending with 0 attempts at most once per 24 h, and shows the old text until the new one is stored" do
      SpecFeeds.with_fixtures do |server|
        user = SpecAccounts.create_user("a@example.test")
        feed = SpecFeeds.feed(server.url("/feeds/fulltext.xml"))
        SpecFeeds.subscribe(user, feed)
        link = server.url("/fulltext/article.html")
        ingest(feed, item("story", link, "First summary."))
        e = Feeds::Entry.get!(guid: "story") # ingest gave the subscriber its row
        Fetching::Worker.new.extract
        Feeds::Entry.filter(pk: e.pk).update(extracted_html: "<p>The old full text.</p>", extraction_attempts: 2)

        ingest(feed, item("story", link, "Second summary.")) # within 24 h of the extraction
        reload(e).extraction_status.should eq "ok"

        Feeds::Entry.filter(pk: e.pk).update(extracted_at: Time.utc - 25.hours)
        ingest(feed, item("story", link, "Third summary."))
        e = reload(e)
        e.extraction_status.should eq "pending"
        e.extraction_attempts.should eq 0

        # Already pending and waiting for a retry: a change keeps the attempts and the wait.
        retry_at = Time.unix_ms((Time.utc + 30.minutes).to_unix_ms)
        Feeds::Entry.filter(pk: e.pk).update(extraction_attempts: 1, extraction_locked_until: retry_at)
        ingest(feed, item("story", link, "Fourth summary."))
        waiting = reload(e)
        waiting.extraction_attempts.should eq 1
        waiting.extraction_locked_until.should eq retry_at
        Feeds::Entry.filter(pk: e.pk).update(extraction_attempts: 0, extraction_locked_until: Feeds::Feed::EPOCH)
        page = Browser.new.sign_in_as(user).get("/all/entries/#{e.id}").content
        page.should contain "The old full text."
        page.should contain "Full text is being loaded"

        Fetching::Worker.new.extract
        e = reload(e)
        e.extraction_status.should eq "ok"
        e.extracted_html.not_nil!.should contain ARTICLE
      end
    end
  end

  describe ".requalify" do
    it "follows a changed setting: pending under always, back to none under never unless another subscriber wants it" do
      feed = SpecFeeds.feed("https://news.example/feed.xml")
      mine = SpecFeeds.subscribe(SpecAccounts.create_user("a@example.test"), feed)
      long = entry(feed, "https://news.example/long", extraction_status: "none", content_html: "<p>#{"x" * 1200}</p>")
      short = entry(feed, "https://news.example/short", extraction_status: "pending", content_html: "<p>Short.</p>")
      done = entry(feed, "https://news.example/done", extraction_status: "ok", extracted_html: "<p>Kept.</p>")

      mine.update!(full_text: "always")
      Pipeline.requalify(feed.id!.to_i64)
      reload(long).extraction_status.should eq "pending"

      mine.update!(full_text: "never")
      Pipeline.requalify(feed.id!.to_i64)
      reload(long).extraction_status.should eq "none"
      reload(short).extraction_status.should eq "none"
      reload(done).extraction_status.should eq "ok"

      SpecFeeds.subscribe(SpecAccounts.create_user("b@example.test"), feed) # auto
      Pipeline.requalify(feed.id!.to_i64)
      reload(short).extraction_status.should eq "pending"
      reload(long).extraction_status.should eq "none"
    end
  end
end
