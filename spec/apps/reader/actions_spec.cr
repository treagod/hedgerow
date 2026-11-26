require "../../spec_helper"

private def row(user : Accounts::User, entry : Feeds::Entry) : Feeds::UserEntry
  user.user_entries.all.get!(entry_id: entry.id)
end

# The `up_to` the page's "Mark all read" form carries (ADR-0028).
private def up_to(page : String) : String
  page.match!(/name="up_to" value="(\d+)"/)[1]
end

# The "Mark all read" form as the page renders it: its action, `up_to` and `next`.
private def mark_read_form(page : String) : {String, String, String}
  form = page[page.index!(%(id="mark-read-confirm"))..]
  form = form[..form.index!("</form>")]
  {form.match!(/action="([^"]+)"/)[1], form.match!(/name="up_to" value="(\d+)"/)[1], HTML.unescape(form.match!(/name="next" value="([^"]+)"/)[1])}
end

# The unread titles of *user*, sorted.
private def unread(user : Accounts::User) : Array(String)
  user.user_entries.all.filter(read: false).join(:entry).map(&.entry!.title.to_s).sort
end

# Stores one RSS item through the real ingest, as the worker would (ADR-0006: rows for every subscriber).
private def ingest(feed : Feeds::Feed, guid : String, published : Time) : Feeds::Entry
  rss = %(<?xml version="1.0"?><rss version="2.0"><channel><title>Feed</title><link>#{feed.url}</link>) +
        %(<item><guid>#{guid}</guid><title>#{guid}</title><link>https://news.example/#{guid}</link>) +
        %(<pubDate>#{HTTP.format_time(published)}</pubDate><description>Text</description></item></channel></rss>)
  Feeds::Ingest.store(feed, Fetching::FeedParser.parse(rss, URI.parse(feed.url!)))
  Feeds::Entry.get!(feed_id: feed.id, guid: guid)
end

describe "Reading actions (ADR-0003, ADR-0028)" do
  it "never marks read an item that arrived while the list was rendered (ADR-0028)" do
    user = SpecAccounts.create_user("user@example.test")
    feed = SpecFeeds.feed("https://news.example/feed.xml")
    SpecFeeds.subscribe(user, feed)
    ingest(feed, "shown", Time.utc - 1.day)
    browser = Browser.new.sign_in_as(user)
    page = ""
    # Between the page's two reads (its rows, and the `up_to` its form carries) a backdated item
    # arrives that sorts onto the page.
    SpecInterleave.run(at: :list_first_read,
      first: -> { page = browser.get("/unread").content; nil },
      second: -> { ingest(feed, "between", Time.utc - 2.days); nil })
    browser.post("/unread/mark-read", {"up_to" => up_to(page)}).status.should eq 302
    unread(user).should contain "between" # shown or not, the form's `up_to` does not reach it
    unread(user).should_not contain "shown"
  end

  it "stars, unstars, marks read and unread one entry; sent twice, the state stays" do
    user = SpecAccounts.create_user("user@example.test")
    feed = SpecFeeds.feed
    SpecFeeds.subscribe(user, feed)
    entry = SpecFeeds.entry(feed, "one")
    SpecFeeds.user_entry(user, entry)
    browser = Browser.new.sign_in_as(user)

    {"star" => {true, false}, "read" => {true, true}, "unstar" => {false, true}, "unread" => {false, false}}.each do |change, (starred, read)|
      before = Time.utc - 1.day
      Feeds::UserEntry.filter(entry_id: entry.id).update(updated_at: before) # so the touch shows within one millisecond
      stamps = Array.new(2) do
        response = browser.post("/entries/#{entry.id}/#{change}", {"next" => "/unread/entries/#{entry.id}"})
        response.status.should eq 302
        response.headers["Location"].should eq "/unread/entries/#{entry.id}"
        current = row(user, entry)
        current.starred?.should eq(starred), "#{change}: starred"
        current.read?.should eq(read), "#{change}: read"
        current.updated_at!
      end
      stamps[0].should be > before
      stamps[1].should eq(stamps[0]), "#{change}: the second post writes nothing"
    end
    browser.get("/entries/#{entry.id}/star").status.should eq 405
    browser.post("/entries/#{entry.id}/archive").status.should eq 404
  end

  it "shows the star button pressed or not, and the read toggle, in the reader" do
    user = SpecAccounts.create_user("user@example.test")
    feed = SpecFeeds.feed
    SpecFeeds.subscribe(user, feed)
    entry = SpecFeeds.entry(feed, "one")
    SpecFeeds.user_entry(user, entry)
    browser = Browser.new.sign_in_as(user)

    page = browser.get("/unread/entries/#{entry.id}").content
    page.should contain %(action="/entries/#{entry.id}/star")
    page.should contain %(id="reader-star" class="icon-button app-star" aria-pressed="false")
    page.should contain %(<input type="hidden" name="next" value="/unread/entries/#{entry.id}">)
    # Opening marked it read: the toggle marks unread and returns to the list.
    page.should contain %(action="/entries/#{entry.id}/unread" class="app-reader-action" data-turbo-frame="_top")
    page.should contain %(<input type="hidden" name="next" value="/unread">)

    browser.post("/entries/#{entry.id}/star", {"next" => "/unread"})
    page = browser.get("/starred/entries/#{entry.id}").content
    page.should contain %(action="/entries/#{entry.id}/unstar" class="app-reader-action">)
    page.should contain %(aria-pressed="true")
    page.should contain %(href="/starred/entries/#{entry.id}" data-turbo-frame="article_reader")
    page.should_not contain "data-unlisted"

    # Unstarred in Starred, the entry stays open and its card is hidden, also after a reload; starred
    # again, the card shows again.
    browser.post("/entries/#{entry.id}/unstar", {"next" => "/starred/entries/#{entry.id}"})
    page = browser.get("/starred/entries/#{entry.id}").content
    page.should contain %(<h1 class="reader-title" id="reader-title")
    page.should contain %(<div class="app-reader-inner" data-entry="#{entry.id}" data-unlisted>)
    page.should match %r{href="/starred/entries/#{entry.id}" data-turbo-frame="article_reader"[^>]* hidden>}
    page.should contain "Nothing starred yet" # CSS shows it while no card is visible
    browser.post("/entries/#{entry.id}/star", {"next" => "/starred/entries/#{entry.id}"})
    page = browser.get("/starred/entries/#{entry.id}").content
    page.should contain %(href="/starred/entries/#{entry.id}" data-turbo-frame="article_reader")
    page.should_not match %r{href="/starred/entries/#{entry.id}" data-turbo-frame="article_reader"[^>]* hidden>}
    page.should_not contain "data-unlisted"
    browser.post("/entries/#{entry.id}/unstar", {"next" => "/starred/entries/#{entry.id}"})
    # Elsewhere a list keeps it.
    page = browser.get("/all/entries/#{entry.id}").content
    page.should contain %(href="/all/entries/#{entry.id}" data-turbo-frame="article_reader")
    page.should_not match %r{data-turbo-frame="article_reader"[^>]* hidden>}
    page.should_not contain "data-unlisted"

    # A precache render leaves the row unread: the toggle then marks read.
    browser.post("/entries/#{entry.id}/unread")
    page = browser.get("/all/entries/#{entry.id}", headers: {"X-Hedgerow-Precache" => "1"}).content
    page.should contain %(action="/entries/#{entry.id}/read")
  end

  it "answers 404 for another user's entry and for an entry without the user's row" do
    user = SpecAccounts.create_user("user@example.test")
    other = SpecAccounts.create_user("other@example.test")
    feed = SpecFeeds.feed
    SpecFeeds.subscribe(other, feed)
    theirs = SpecFeeds.entry(feed, "theirs")
    SpecFeeds.user_entry(other, theirs)
    nobodys = SpecFeeds.entry(feed, "nobodys")
    browser = Browser.new.sign_in_as(user)

    Reader::EntryChangeHandler::CHANGES.each do |change|
      browser.post("/entries/#{theirs.id}/#{change}").status.should eq 404
      browser.post("/entries/#{nobodys.id}/#{change}").status.should eq 404
    end
    row(other, theirs).starred?.should be_false
    row(other, theirs).read?.should be_false
  end

  it "redirects back only to a path on this site" do
    user = SpecAccounts.create_user("user@example.test")
    feed = SpecFeeds.feed
    SpecFeeds.subscribe(user, feed)
    entry = SpecFeeds.entry(feed, "one")
    SpecFeeds.user_entry(user, entry)
    browser = Browser.new.sign_in_as(user)

    browser.post("/entries/#{entry.id}/star", {"next" => "/feeds/1/entries/2?show=all"}).headers["Location"].should eq "/feeds/1/entries/2?show=all"
    {"//evil.example/x", "https://evil.example/", "/\\evil.example", "/x\n/y", ""}.each do |target|
      browser.post("/entries/#{entry.id}/star", {"next" => target}).headers["Location"].should eq "/unread"
    end
    browser.post("/entries/#{entry.id}/star").headers["Location"].should eq "/unread"
  end

  it "marks all read in each list, only rows up to up_to, and only the list's rows" do
    user = SpecAccounts.create_user("user@example.test")
    folder = Feeds::Folder.create!(user: user, name: "Reading")
    news = SpecFeeds.feed("https://news.example/feed.xml")
    blog = SpecFeeds.feed("https://blog.example/feed.xml")
    news_sub = SpecFeeds.subscribe(user, news, folder: folder)
    blog_sub = SpecFeeds.subscribe(user, blog)
    now = Time.utc
    browser = Browser.new.sign_in_as(user)

    lists = {
      "/unread" => ["blog-new", "blog-old", "news-new", "news-old"], "/today" => ["blog-new", "news-new"],
      "/all" => ["blog-new", "blog-old", "news-new", "news-old"], "/starred" => ["news-new"],
      "/feeds/#{blog_sub.id}" => ["blog-new", "blog-old"], "/folders/#{folder.id}" => ["news-new", "news-old"],
    }
    lists.each do |list, marked|
      Feeds::UserEntry.all.delete
      Feeds::Entry.all.delete
      {news => "news", blog => "blog"}.each do |feed, name|
        SpecFeeds.user_entry(user, SpecFeeds.entry(feed, "#{name}-new", now, title: "#{name}-new"), starred: name == "news")
        SpecFeeds.user_entry(user, SpecFeeds.entry(feed, "#{name}-old", now - 3.days, title: "#{name}-old"))
      end
      page = browser.get(list).content
      limit = up_to(page)
      page.should contain %(action="#{list}/mark-read")

      # ADR-0028: an item that arrives after the render, dated a week ago, stays unread.
      # In /starred and the blog's list it must be starred and the blog's; in Today, from today.
      late = if list == "/starred" || list.starts_with?("/feeds") || list == "/today"
               SpecFeeds.user_entry(user, SpecFeeds.entry(blog, "late", now, title: "late"), starred: true)
             else
               SpecFeeds.user_entry(user, SpecFeeds.entry(news, "late", now - 7.days, title: "late"))
             end

      response = browser.post("#{list}/mark-read", {"up_to" => limit, "next" => list})
      response.status.should eq 302
      response.headers["Location"].should eq list
      everything = ["blog-new", "blog-old", "news-new", "news-old", late.entry!.title.to_s].sort
      unread(user).should eq((everything - marked).sort), list
      # Twice changes nothing more.
      browser.post("#{list}/mark-read", {"up_to" => limit}).status.should eq 302
      unread(user).should eq((everything - marked).sort), list
    end
    news_sub.reload # still subscribed
  end

  it "answers 400 without a numeric up_to, and 404 for another user's feed or folder" do
    user = SpecAccounts.create_user("user@example.test")
    other = SpecAccounts.create_user("other@example.test")
    feed = SpecFeeds.feed
    SpecFeeds.subscribe(user, feed)
    entry = SpecFeeds.entry(feed, "one")
    SpecFeeds.user_entry(user, entry)
    folder = Feeds::Folder.create!(user: other, name: "Theirs")
    theirs = SpecFeeds.subscribe(other, feed, folder: folder)
    browser = Browser.new.sign_in_as(user)

    [{} of String => String, {"up_to" => ""}, {"up_to" => "abc"}, {"up_to" => "1.5"},
     {"up_to" => "9223372036854775808"}, {"up_to" => "99999999999999999999999"}].each do |data|
      browser.post("/unread/mark-read", data).status.should eq(400), data.inspect
    end
    row(user, entry).read?.should be_false
    # Below every id: nothing to mark.
    browser.post("/unread/mark-read", {"up_to" => "-1"}).status.should eq 302
    row(user, entry).read?.should be_false
    browser.post("/feeds/#{theirs.id}/mark-read", {"up_to" => "999999"}).status.should eq 404
    browser.post("/folders/#{folder.id}/mark-read", {"up_to" => "999999"}).status.should eq 404
    browser.get("/unread/mark-read").status.should eq 405
    # Without `next` the list itself.
    browser.post("/all/mark-read", {"up_to" => Int64::MAX.to_s}).headers["Location"].should eq "/all"
    row(user, entry).read?.should be_true
  end

  it "marks read through the rendered form of a long list up to the list's largest id, not the page's (ADR-0028)" do
    user = SpecAccounts.create_user("user@example.test")
    other = SpecAccounts.create_user("other@example.test")
    folder = Feeds::Folder.create!(user: user, name: "Reading")
    feed = SpecFeeds.feed("https://news.example/feed.xml")
    subscription = SpecFeeds.subscribe(user, feed, folder: folder)
    SpecFeeds.subscribe(other, feed)
    now = Time.utc
    browser = Browser.new.sign_in_as(user)

    {"/feeds/#{subscription.id}", "/folders/#{folder.id}"}.each do |list|
      Feeds::UserEntry.all.delete
      Feeds::Entry.all.delete
      # 35 items through the real ingest; the last one stored, with the largest id, is the oldest, so
      # it sorts onto the second page.
      items = (1..35).map { |i| ingest(feed, "item-#{i}", now - i.hours) }
      oldest = ingest(feed, "oldest", now - 3.days)
      largest = row(user, oldest).id!
      user.user_entries.all.maximum(:id).should eq largest
      open = items.first
      page = browser.get("#{list}/entries/#{open.id}?show=all").content
      page.scan(%r{<h2 class="article-preview-title">}).size.should eq 30
      page.should_not contain %(<h2 class="article-preview-title">oldest</h2>)

      action, limit, back = mark_read_form(page)
      action.should eq "#{list}/mark-read"
      limit.should eq largest.to_s
      back.should eq "#{list}/entries/#{open.id}?show=all"

      late = ingest(feed, "late", now - 7.days) # arrives after the render, a week old
      response = browser.post(action, {"up_to" => limit, "next" => back})
      response.status.should eq 302
      response.headers["Location"].should eq back
      unread(user).should eq ["late"]
      row(user, late).id!.should be > largest
      other.user_entries.all.filter(read: true).exists?.should be_false # the other subscriber's rows stay
      other.user_entries.all.count.should eq 37

      # Back to the open article, still in its list.
      reader = browser.get(back).content
      reader.should contain %(<h1 class="reader-title" id="reader-title" tabindex="-1">item-1</h1>)
      reader.should contain %(href="#{back}")
    end
  end

  it "returns from the rendered Mark all read and folder forms only to a path on this site, whatever the Referer" do
    user = SpecAccounts.create_user("user@example.test")
    folder = Feeds::Folder.create!(user: user, name: "Reading")
    feed = SpecFeeds.feed
    SpecFeeds.subscribe(user, feed, folder: folder)
    SpecFeeds.user_entry(user, SpecFeeds.entry(feed, "one"))
    browser = Browser.new.sign_in_as(user)
    foreign = {"Referer" => "https://evil.example/page"}

    page = browser.get("/folders/#{folder.id}?show=all").content
    action, limit, _ = mark_read_form(page)
    toggle = page.match!(%r{<form method="post" action="(/folders/\d+/toggle)"[^>]*>.*?name="collapsed" value="([01])"}m)
    {"//evil.example/x", "https://evil.example/", "/\\evil.example", ""}.each do |target|
      browser.post(action, {"up_to" => limit, "next" => target}, headers: foreign).headers["Location"].should eq "/folders/#{folder.id}"
      browser.post(toggle[1], {"collapsed" => toggle[2], "next" => target}, headers: foreign).headers["Location"].should eq "/"
    end
  end

  it "renders no Mark all read on an empty list" do
    user = SpecAccounts.create_user("user@example.test")
    Browser.new.sign_in_as(user).get("/unread").content.should_not contain %(name="up_to")
  end
end
