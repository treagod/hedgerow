require "../../spec_helper"

private def titles(response : Marten::HTTP::Response) : Array(String)
  response.status.should eq 200
  response.content.scan(%r{<h2 class="article-preview-title">([^<]*)</h2>}).map(&.[1])
end

# A user subscribed to one feed with *count* unread entries, one a minute apart; e0 is the newest.
private def reader_with(count : Int32) : {Accounts::User, Feeds::Subscription, Array(Feeds::Entry)}
  user = SpecAccounts.create_user("user@example.test")
  feed = SpecFeeds.feed
  subscription = SpecFeeds.subscribe(user, feed)
  now = Time.utc
  entries = (0...count).map do |i|
    SpecFeeds.entry(feed, "e#{i}", now - (i + 1).minutes, title: "e#{i}").tap { |e| SpecFeeds.user_entry(user, e) }
  end
  {user, subscription, entries}
end

private def row(user : Accounts::User, entry : Feeds::Entry) : Feeds::UserEntry
  user.user_entries.all.get!(entry_id: entry.id)
end

describe "Opening an entry (ADR-0003)" do
  it "renders the whole shell with the entry open and its card current, and marks it read" do
    user, _, entries = reader_with(3)
    browser = Browser.new.sign_in_as(user)
    response = browser.get("/unread/entries/#{entries[1].id}")
    response.status.should eq 200
    response.headers["Cache-Control"].should eq "no-store" # Back loads it again
    page = response.content
    page.should contain %(data-mobile-view="reader")
    page.should contain %(<h1 class="reader-title" id="reader-title" tabindex="-1">e1</h1>)
    page.should contain %(href="/unread/entries/#{entries[1].id}" data-turbo-frame="article_reader" data-turbo-action="advance" aria-current="true")
    page.should contain %(<turbo-frame id="sidebar")
    row(user, entries[1]).read?.should be_true
    row(user, entries[0]).read?.should be_false

    browser.get("/unread").content.should contain %(data-mobile-view="list")
  end

  it "marks read on a plain GET and a frame GET, not on a prefetch, a precache or a HEAD" do
    user, _, entries = reader_with(2)
    browser = Browser.new.sign_in_as(user)
    path = "/unread/entries/#{entries[0].id}"
    {
      {"Sec-Purpose" => "prefetch"}, {"Sec-Purpose" => "prefetch;prerender"},
      {"X-Sec-Purpose" => "prefetch"}, {"X-Hedgerow-Precache" => "1"},
      {"Turbo-Frame" => "article_reader", "X-Sec-Purpose" => "prefetch"},
    }.each do |headers|
      browser.get(path, headers: headers).status.should eq 200
      row(user, entries[0]).read?.should be_false
    end
    browser.head(path).status.should eq 405
    row(user, entries[0]).read?.should be_false

    browser.get(path).status.should eq 200
    opened = row(user, entries[0])
    opened.read?.should be_true
    browser.get(path).status.should eq 200 # again: the row is already read and keeps its updated_at
    row(user, entries[0]).updated_at.should eq opened.updated_at

    browser.get("/unread/entries/#{entries[1].id}", headers: {"Turbo-Frame" => "article_reader"}).status.should eq 200
    row(user, entries[1]).read?.should be_true
  end

  it "answers 404, marking nothing read, for an entry without the user's row on every list and for one outside the feed or folder" do
    user, subscription, entries = reader_with(1)
    folder = Feeds::Folder.create!(user: user, name: "Reading")
    subscription.update!(folder: folder)
    elsewhere = SpecFeeds.feed("https://elsewhere.example/feed.xml")
    SpecFeeds.subscribe(user, elsewhere)
    foreign = SpecFeeds.entry(elsewhere, "foreign")
    SpecFeeds.user_entry(user, foreign)
    other = SpecAccounts.create_user("other@example.test")
    their_feed = SpecFeeds.feed("https://theirs.example/feed.xml")
    their_folder = Feeds::Folder.create!(user: other, name: "Theirs")
    their_subscription = SpecFeeds.subscribe(other, their_feed, folder: their_folder)
    theirs = SpecFeeds.entry(their_feed, "theirs")
    SpecFeeds.user_entry(other, theirs, starred: true)

    browser = Browser.new.sign_in_as(user)
    lists = {"/unread", "/starred", "/today", "/all", "/feeds/#{subscription.id}", "/folders/#{folder.id}"}
    lists.each do |list|
      [{} of String => String, {"Turbo-Frame" => "article_reader"}].each do |headers|
        browser.get("#{list}/entries/#{theirs.id}", headers: headers).status.should eq 404
        browser.get("#{list}/entries/#{theirs.id}?show=all", headers: headers).status.should eq 404
        browser.get("#{list}/entries/999999", headers: headers).status.should eq 404
      end
    end
    row(other, theirs).read?.should be_false

    # Another user's feed or folder in the URL, with an entry this user has a row for.
    {"/feeds/#{their_subscription.id}", "/folders/#{their_folder.id}"}.each do |list|
      browser.get("#{list}/entries/#{entries[0].id}").status.should eq 404
      browser.get("#{list}/entries/#{entries[0].id}?show=all", headers: {"Turbo-Frame" => "article_reader"}).status.should eq 404
    end
    # The user's own entry, from another of their feeds than the URL's.
    browser.get("/feeds/#{subscription.id}/entries/#{foreign.id}").status.should eq 404
    browser.get("/folders/#{folder.id}/entries/#{foreign.id}?show=all").status.should eq 404
    empty = Feeds::Folder.create!(user: user, name: "Empty")
    browser.get("/folders/#{empty.id}/entries/#{entries[0].id}").status.should eq 404
    row(user, foreign).read?.should be_false
    row(user, entries[0]).read?.should be_false
    browser.get("/folders/#{folder.id}/entries/#{entries[0].id}").status.should eq 200
    row(user, entries[0]).read?.should be_true
  end

  it "keeps the opened entry in Unread, also on a later page with current=" do
    user, _, entries = reader_with(Reader::Scope::PAGE_SIZE + 5)
    browser = Browser.new.sign_in_as(user)
    first = entries[2]
    titles(browser.get("/unread/entries/#{first.id}")).should contain "e2"
    titles(browser.get("/unread/entries/#{first.id}")).size.should eq Reader::Scope::PAGE_SIZE
    titles(browser.get("/unread")).should_not contain "e2"

    # e32 sorts onto the second page: after a cursor at e29, which is on the first page.
    late = entries[32]
    browser.get("/unread/entries/#{late.id}").status.should eq 200
    last = row(user, entries[Reader::Scope::PAGE_SIZE - 1])
    cursor = "#{last.published_at!.to_unix},#{last.id}"
    titles(browser.get("/unread?before=#{cursor}&current=#{late.id}")).should contain "e32"
    titles(browser.get("/unread?before=#{cursor}")).should_not contain "e32"
    # current= on a page it does not sort onto adds nothing.
    titles(browser.get("/unread?current=#{late.id}")).should_not contain "e32"
  end

  it "answers 400 for a malformed cursor, and an entry URL with one marks nothing read" do
    user, _, entries = reader_with(1)
    browser = Browser.new.sign_in_as(user)
    {"abc", "1700000000", "1700000000,", ",5", "1700000000,x", "99999999999999999999,1"}.each do |cursor|
      browser.get("/unread?before=#{URI.encode_www_form(cursor)}").status.should eq 400
      browser.get("/unread/entries/#{entries[0].id}?before=#{URI.encode_www_form(cursor)}").status.should eq 400
    end
    row(user, entries[0]).read?.should be_false
  end

  it "links the previous and next entries in the list's order, and leaves them out at the ends" do
    user, _, entries = reader_with(3)
    browser = Browser.new.sign_in_as(user)
    newest = browser.get("/all/entries/#{entries[0].id}").content
    newest.should_not contain %(rel="prev")
    newest.should contain %(href="/all/entries/#{entries[1].id}" rel="next")
    middle = browser.get("/all/entries/#{entries[1].id}").content
    middle.should contain %(href="/all/entries/#{entries[0].id}" rel="prev")
    middle.should contain %(href="/all/entries/#{entries[2].id}" rel="next")
    oldest = browser.get("/all/entries/#{entries[2].id}").content
    oldest.should contain %(href="/all/entries/#{entries[1].id}" rel="prev")
    oldest.should_not contain %(rel="next")
  end

  it "pages and finds the neighbours by the cursor over equal timestamps, across the page boundary" do
    user = SpecAccounts.create_user("user@example.test")
    feed = SpecFeeds.feed
    SpecFeeds.subscribe(user, feed)
    at = Time.utc - 1.hour
    count = Reader::Scope::PAGE_SIZE + 2
    # One timestamp for every row: user_entries.id decides, the newest row first (t31, t30, … t0).
    rows = (0...count).map { |i| SpecFeeds.user_entry(user, SpecFeeds.entry(feed, "t#{i}", at, title: "t#{i}")) }
    order = (0...count).map { |i| "t#{count - 1 - i}" }
    browser = Browser.new.sign_in_as(user)

    titles(browser.get("/all")).should eq order[0, Reader::Scope::PAGE_SIZE]
    last = rows[count - Reader::Scope::PAGE_SIZE] # t2, the first page's last row
    titles(browser.get("/all?before=#{at.to_unix},#{last.id}")).should eq ["t1", "t0"]

    url = ->(i : Int32) { "/all/entries/#{rows[i].entry_id}" }
    page = browser.get(url.call(2)).content
    page.should contain %(href="#{url.call(3)}" rel="prev")
    page.should contain %(href="#{url.call(1)}" rel="next")
    page = browser.get(url.call(1)).content
    page.should contain %(href="#{url.call(2)}" rel="prev")
    page.should contain %(href="#{url.call(0)}" rel="next")
  end

  it "renders content through the image proxy, with the feed's language, and only http(s) originals" do
    user = SpecAccounts.create_user("user@example.test")
    feed = SpecFeeds.feed(language: "de-AT")
    SpecFeeds.subscribe(user, feed)
    entry = SpecFeeds.entry(feed, "pic", content_html: %(<p><img src="https://cdn.example/a.png" alt=""></p>),
      url: "javascript:alert(1)")
    SpecFeeds.user_entry(user, entry)
    page = Browser.new.sign_in_as(user).get("/all/entries/#{entry.id}").content
    page.should contain %(<div class="reader-copy" data-reading-source="feed" lang="de-AT">)
    page.should contain %(src="/img/)
    page.should_not contain "cdn.example"
    page.should_not contain "javascript:"
  end

  it "renders hostile feed values from ingest as text, both images through the proxy, under the CSP" do
    user = SpecAccounts.create_user("user@example.test")
    feed = SpecFeeds.feed("https://hostile.example/feed.xml")
    folder = Feeds::Folder.create!(user: user, name: %(<b onclick="alert(5)">Folder</b>))
    SpecFeeds.subscribe(user, feed, folder: folder)
    rss = %(<?xml version="1.0"?><rss version="2.0" xmlns:dc="http://purl.org/dc/elements/1.1/" ) +
          %(xmlns:media="http://search.yahoo.com/mrss/"><channel><title>&lt;i onmouseover="alert(1)"&gt;Feed&lt;/i&gt;</title>) +
          %(<link>https://hostile.example/</link><language>de-AT</language><item><guid>x1</guid>) +
          %(<title>&lt;script&gt;alert(2)&lt;/script&gt; Title</title><dc:creator>&lt;img src=x onerror="alert(3)"&gt;</dc:creator>) +
          %(<pubDate>#{HTTP.format_time(Time.utc - 1.hour)}</pubDate>) +
          %(<description>&lt;p&gt;Body &lt;img src="https://cdn.example/a.png" onerror="alert(4)"&gt;&lt;script&gt;alert(6)&lt;/script&gt;&lt;/p&gt;</description>) +
          %(<media:thumbnail url="https://cdn.example/thumb.png"/></item></channel></rss>)
    Feeds::Ingest.store(feed, Fetching::FeedParser.parse(rss, URI.parse(feed.url!)))
    entry = Feeds::Entry.get!(feed_id: feed.id, guid: "x1")
    entry.content_html.not_nil!.should_not match(/onerror|<script/i) # stored sanitized (ADR-0010)

    browser = Browser.new.sign_in_as(user)
    pages = {
      "list"    => browser.get("/all"),
      "folder"  => browser.get("/folders/#{folder.id}"),
      "reader"  => browser.get("/all/entries/#{entry.id}"),
      "sidebar" => browser.get("/sidebar?path=/all"),
    }
    pages.each do |name, response|
      response.status.should eq 200
      response.headers["Content-Security-Policy"].should match(/\Adefault-src 'self'; script-src 'self' 'nonce-[^']+'; /)
      html = response.content
      # Only the page's own scripts: the nonce'd importmap and the module from /assets/.
      html.scan(/<script\b[^>]*>/).map(&.[0]).reject(&.matches?(/\A<script type="(importmap" nonce|module" src)="/)).should be_empty, name
      html.should_not match(/<(img|i|b)\s[^>]*\bon[a-z]+=/i), name
      html.should_not contain("cdn.example")
    end
    {"list", "folder", "reader"}.each { |name| pages[name].content.should contain("&lt;script&gt;alert(2)&lt;/script&gt; Title") }
    pages["sidebar"].content.should contain("&lt;b onclick=")
    reader = pages["reader"].content
    reader.should contain("&lt;img src=x onerror=") # the author, as text
    reader.should contain(%(<div class="reader-copy" data-reading-source="feed" lang="de-AT">))

    # Each proxied URL decodes to its original: the card's thumbnail, the body's image.
    proxied = ->(html : String) do
      html.scan(%r{/img/([^/"]+)/([^"]+)"}).map { |m| Reader::ImageURL.verify(m[1], m[2]) }
    end
    proxied.call(pages["list"].content).should eq ["https://cdn.example/thumb.png"]
    proxied.call(reader).should contain "https://cdn.example/a.png"
  end
end
