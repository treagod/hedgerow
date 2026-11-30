require "../../spec_helper"
require "http/server"

private ARTICLE = "pleached and staked like a woven fence"

# A user subscribed to the fixture feed, with one entry linking to *path* on the fixture server.
private def reader(server : HedgerowTest::FixtureServer, path : String, status = "pending") : {Browser, Feeds::Entry}
  user = SpecAccounts.create_user("user@example.test")
  feed = SpecFeeds.feed(server.url("/feeds/fulltext.xml"))
  SpecFeeds.subscribe(user, feed)
  entry = SpecFeeds.entry(feed, "story", url: server.url(path), extraction_status: status, content_html: "<p>The feed's summary.</p>")
  SpecFeeds.user_entry(user, entry)
  {Browser.new.sign_in_as(user), entry}
end

private def status(entry : Feeds::Entry) : String
  Feeds::Entry.get!(pk: entry.pk).extraction_status!
end

private def frame_headers(entry : Feeds::Entry) : Hash(String, String)
  {"Turbo-Frame" => "full_text_#{entry.id}"}
end

describe Reader::FullTextHandler do
  it "renders a pending entry's frame lazily, with the feed content and the reload link meanwhile" do
    SpecFeeds.with_fixtures do |server|
      browser, entry = reader(server, "/fulltext/article.html")
      page = browser.get("/unread/entries/#{entry.id}").content
      page.should contain %(<turbo-frame id="full_text_#{entry.id}" class="app-full-text" src="/entries/#{entry.id}/full-text?next=%2Funread%2Fentries%2F#{entry.id}" loading="lazy">)
      page.should contain "Full text is being loaded"
      page.should contain "The feed's summary."
      page.should contain %(<a id="reader-full-text-reload" href="/entries/#{entry.id}/full-text?next=%2Funread%2Fentries%2F#{entry.id}" data-turbo-prefetch="false">Check again</a>)
      page.should contain %(<div class="reader-copy" data-reading-source="feed">)
      server.request_count("/fulltext/article.html").should eq 0 # the page itself fetches nothing
    end
  end

  it "extracts a pending entry inside the frame's request and answers the frame alone" do
    SpecFeeds.with_fixtures do |server|
      browser, entry = reader(server, "/fulltext/article.html")
      response = browser.get("/entries/#{entry.id}/full-text?next=/unread/entries/#{entry.id}", headers: frame_headers(entry))
      response.status.should eq 200
      html = response.content
      html.strip.should start_with %(<turbo-frame id="full_text_#{entry.id}" class="app-full-text">) # no src: it does not load itself
      html.should contain "Full text"
      html.should contain ARTICLE
      html.should contain %(<div class="reader-copy" data-reading-source="full">)
      html.should_not contain "app-reader-inner"
      response.headers["Cache-Control"].should eq "no-store"
      status(entry).should eq "ok"

      # Again: nothing left to extract.
      browser.get("/entries/#{entry.id}/full-text", headers: frame_headers(entry)).content.should contain ARTICLE
      server.request_count("/fulltext/article.html").should eq 1
    end
  end

  it "goes back to the reader without a frame (no JavaScript), after extracting" do
    SpecFeeds.with_fixtures do |server|
      browser, entry = reader(server, "/fulltext/article.html")
      response = browser.get("/entries/#{entry.id}/full-text?next=/unread/entries/#{entry.id}")
      response.status.should eq 302
      response.headers["Location"].should eq "/unread/entries/#{entry.id}"
      status(entry).should eq "ok"
      browser.get("/entries/#{entry.id}/full-text?next=//evil.example/").headers["Location"].should eq "/all/entries/#{entry.id}"
    end
  end

  it "loads the full text on POST and redirects back to next" do
    SpecFeeds.with_fixtures do |server|
      browser, entry = reader(server, "/fulltext/article.html", status: "none")
      page = browser.get("/unread/entries/#{entry.id}").content
      page.should contain "Feed content"
      page.should contain %(<form method="post" action="/entries/#{entry.id}/full-text" class="app-full-text-load" data-turbo-frame="article_reader">)
      page.should contain %(data-turbo-submits-with="Full text is being loaded">Load full text</button>)
      response = browser.post("/entries/#{entry.id}/full-text", {"next" => "/unread/entries/#{entry.id}"})
      response.status.should eq 302
      response.headers["Location"].should eq "/unread/entries/#{entry.id}"
      status(entry).should eq "ok"
      browser.get("/unread/entries/#{entry.id}").content.should contain ARTICLE
    end
  end

  it "tries a failed entry again on POST, and leaves paywalled and blocked entries alone" do
    SpecFeeds.with_fixtures do |server|
      browser, entry = reader(server, "/fulltext/article.html", status: "failed")
      browser.post("/entries/#{entry.id}/full-text", {"next" => "/unread"})
      status(entry).should eq "ok"
      %w(paywalled blocked).each do |state|
        Feeds::Entry.filter(pk: entry.pk).update(extraction_status: state, extracted_html: nil)
        browser.post("/entries/#{entry.id}/full-text", {"next" => "/unread"}).status.should eq 302
        status(entry).should eq state
      end
      server.request_count("/fulltext/article.html").should eq 1
    end
  end

  it "extracts nothing for a prefetch or the service worker's precache" do
    SpecFeeds.with_fixtures do |server|
      browser, entry = reader(server, "/fulltext/article.html")
      [{"Sec-Purpose" => "prefetch"}, {"X-Hedgerow-Precache" => "1"}].each do |headers|
        browser.get("/entries/#{entry.id}/full-text", headers: frame_headers(entry).merge(headers)).content
          .should contain "Full text is being loaded"
      end
      status(entry).should eq "pending"
      server.request_count("/fulltext/article.html").should eq 0
    end
  end

  it "extracts inside readers' requests at most #{Extraction::Pipeline::READER_SLOTS} at once per process, one per host" do
    SpecFeeds.with_fixtures do |server|
      Fetching::SafeHTTP.resolver = ->(host : String) { host.ends_with?(".test") ? ["127.0.0.1"] : [] of String }
      feed = SpecFeeds.feed(server.url("/feeds/fulltext.xml"))
      run = ->(url : String, seconds : Int32) do
        e = SpecFeeds.entry(feed, "e-#{Random::Secure.hex(4)}", url: url, extraction_status: "pending")
        outcome = Channel(String?).new(1)
        spawn { outcome.send(Extraction::Pipeline.run_for_reader(e, Time.instant + seconds.seconds)) }
        outcome
      end

      # One host: the second request waits for the first, the third gives up after half its time.
      first = run.call("http://same.test:#{server.port}/slow?ms=1500&first", 10)
      second = run.call("http://same.test:#{server.port}/slow?ms=200&second", 10)
      third = run.call("http://same.test:#{server.port}/slow?ms=200&third", 1)
      third.receive.should be_nil # waited 0.5 s, no claim
      first.receive.should eq "failed" # /slow is no HTML page
      second.receive.should eq "failed"
      server.max_concurrency_for_host("same.test:#{server.port}").should eq 1

      # Six hosts at once: four extract, two wait for a slot.
      outcomes = (1..6).map { |n| run.call("http://h#{n}.test:#{server.port}/slow?ms=300", 10) }
      outcomes.map(&.receive).should eq ["failed"] * 6
      server.max_concurrency_for("/slow").should eq Extraction::Pipeline::READER_SLOTS
    end
  end

  it "shows a pending entry that waits for its retry as waiting, with nothing that could only ask again" do
    SpecFeeds.with_fixtures do |server|
      browser, entry = reader(server, "/fulltext/article.html")
      Feeds::Entry.filter(pk: entry.pk).update(extraction_attempts: 1, extraction_locked_until: Time.utc + 30.minutes)
      page = browser.get("/all/entries/#{entry.id}").content
      page.should contain "Full text could not be loaded yet; Hedgerow will try again later"
      page.should_not contain "Check again"
      page.should contain %(<turbo-frame id="full_text_#{entry.id}" class="app-full-text">)
      server.request_count("/fulltext/article.html").should eq 0
    end
  end

  it "shows a never subscriber the feed's content and stored text only after Load full text, fetching nothing" do
    SpecFeeds.with_fixtures do |server|
      feed = SpecFeeds.feed(server.url("/feeds/fulltext.xml"))
      auto_user = SpecAccounts.create_user("auto@example.test")
      never_user = SpecAccounts.create_user("never@example.test")
      SpecFeeds.subscribe(auto_user, feed)
      SpecFeeds.subscribe(never_user, feed, full_text: "never")
      stored = SpecFeeds.entry(feed, "stored", url: server.url("/fulltext/article.html"), extraction_status: "ok",
        extracted_html: "<p>#{ARTICLE}, stored once for both.</p>", content_html: "<p>The feed's summary.</p>")
      pending = SpecFeeds.entry(feed, "pending", url: server.url("/fulltext/article.html?pending"), extraction_status: "pending",
        content_html: "<p>The feed's summary.</p>")
      [auto_user, never_user].each { |user| [stored, pending].each { |e| SpecFeeds.user_entry(user, e) } }
      auto_reader = Browser.new.sign_in_as(auto_user)
      never_reader = Browser.new.sign_in_as(never_user)

      auto_reader.get("/all/entries/#{stored.id}").content.should contain ARTICLE
      auto_reader.get("/all/entries/#{pending.id}").content.should contain %(src="/entries/#{pending.id}/full-text?)

      # The same entries for the never subscriber: the feed's content, no frame request, the button.
      page = never_reader.get("/all/entries/#{stored.id}").content
      page.should_not contain ARTICLE
      page.should contain "The feed's summary."
      page.should contain %(<p class="app-reader-state" data-state="none"><span class="app-reader-state-label">Feed content</span>)
      page.should contain %(<div class="reader-copy" data-reading-source="feed">)
      page.should contain %(<form method="post" action="/entries/#{stored.id}/full-text" class="app-full-text-load")
      page = never_reader.get("/all/entries/#{pending.id}").content
      page.should_not contain %(src="/entries/#{pending.id}/full-text)
      page.should_not contain "Check again"
      page.should contain "Load full text"

      # Load full text: the stored text, without fetching it again.
      response = never_reader.post("/entries/#{stored.id}/full-text", {"next" => "/all/entries/#{stored.id}?show=all"})
      response.status.should eq 302
      response.headers["Location"].should eq "/all/entries/#{stored.id}?show=all&full_text=1"
      page = never_reader.get(response.headers["Location"]).content
      page.should contain ARTICLE
      page.should contain %(<div class="reader-copy" data-reading-source="full">)
      page.should_not contain "Load full text"
      server.request_count("/fulltext/article.html").should eq 0
      status(stored).should eq "ok"

      # The auto subscriber is sent back unchanged.
      auto_reader.post("/entries/#{stored.id}/full-text", {"next" => "/all/entries/#{stored.id}"})
        .headers["Location"].should eq "/all/entries/#{stored.id}"
    end
  end

  it "answers 404 for an entry of another user" do
    SpecFeeds.with_fixtures do |server|
      _, entry = reader(server, "/fulltext/article.html")
      stranger = Browser.new.sign_in_as(SpecAccounts.create_user("stranger@example.test"))
      stranger.get("/entries/#{entry.id}/full-text", headers: frame_headers(entry)).status.should eq 404
      stranger.post("/entries/#{entry.id}/full-text").status.should eq 404
      status(entry).should eq "pending"
      server.request_count("/fulltext/article.html").should eq 0
    end
  end

  it "shows each state's label and the link to the original" do
    SpecFeeds.with_fixtures do |server|
      browser, entry = reader(server, "/fulltext/article.html")
      {
        "none"      => "Feed content",
        "ok"        => "Full text",
        "pending"   => "Full text is being loaded",
        "paywalled" => "Preview only: this article is behind a paywall",
        "failed"    => "Full text could not be loaded",
        "blocked"   => "The site does not allow loading it automatically.",
      }.each do |state, label|
        Feeds::Entry.filter(pk: entry.pk).update(extraction_status: state, extracted_html: state == "ok" ? "<p>#{ARTICLE}</p>" : nil,
          extraction_locked_until: Time.utc + 1.hour) # pending: the frame cannot claim it
        page = browser.get("/all/entries/#{entry.id}").content
        page.should contain label
        page.should contain %(<p class="app-reader-state" data-state="#{state}">)
        page.should contain %(data-reading-source="#{state == "ok" ? "full" : "feed"}")
        page.should contain %(<a href="#{server.url("/fulltext/article.html")}" target="_blank" rel="noopener noreferrer">Open the original</a>)
        (page.includes?(ARTICLE)).should eq(state == "ok")
        frame = browser.get("/entries/#{entry.id}/full-text", headers: frame_headers(entry)).content
        frame.should contain label
      end
    end
  end

  it "gives the frame and the POST one 10 s deadline for robots.txt and the page together, and leaves a timeout to the worker" do
    Reader::FullTextHandler::DEADLINE.should eq 10.seconds
    server = HTTP::Server.new do |context|
      sleep 6.seconds # robots.txt, then the page: 12 s in all
      context.response.content_type = "text/html"
      context.response.print File.read("spec/fixtures/fulltext/article.html") unless context.request.path == "/robots.txt"
    end
    port = server.bind_tcp("127.0.0.1", 0).port
    spawn { server.listen }
    Fiber.yield
    Fetching::SafeHTTP.allow_loopback_for_specs!(port)
    user = SpecAccounts.create_user("user@example.test")
    feed = SpecFeeds.feed("http://127.0.0.1:#{port}/feed.xml")
    SpecFeeds.subscribe(user, feed)
    entry = SpecFeeds.entry(feed, "slow", url: "http://127.0.0.1:#{port}/article", extraction_status: "pending")
    SpecFeeds.user_entry(user, entry)
    started = Time.instant
    Browser.new.sign_in_as(user).get("/entries/#{entry.id}/full-text", headers: frame_headers(entry)).content
      .should contain "Full text is being loaded"
    (Time.instant - started).should be_close(10.seconds, 1.second)
    after = Feeds::Entry.get!(pk: entry.pk)
    after.extraction_status.should eq "pending"
    after.extraction_attempts.should eq 0 # no attempt used: the worker's 30 s may be enough
    after.extraction_locked_until.should eq Feeds::Feed::EPOCH
    Extraction::Pipeline.pending(Time.utc, 20).map(&.[0]).should eq [entry.id]
  ensure
    server.try &.close
  end
end
