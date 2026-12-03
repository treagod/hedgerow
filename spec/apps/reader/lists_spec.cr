require "../../spec_helper"

# The titles of the cards on *page*, in order.
private def titles(response : Marten::HTTP::Response) : Array(String)
  response.status.should eq 200
  response.content.scan(%r{<h2 class="article-preview-title">([^<]*)</h2>}).map(&.[1])
end

private def entry(feed : Feeds::Feed, guid : String, published : Time) : Feeds::Entry
  SpecFeeds.entry(feed, guid, published, title: guid)
end

describe "Reading lists (ADR-0003)" do
  it "redirects / to /unread, and asks a signed-out visitor to sign in" do
    user = SpecAccounts.create_user("user@example.test")
    Browser.new.sign_in_as(user).get("/").headers["Location"].should eq "/unread"
    Browser.new.get("/").headers["Location"].should start_with "/sign-in"
    Browser.new.get("/unread").headers["Location"].should start_with "/sign-in"
    Browser.new.get("/sidebar").headers["Location"].should start_with "/sign-in"
  end

  it "shows each list's entries for the signed-in user only, newest first" do
    user = SpecAccounts.create_user("user@example.test")
    other = SpecAccounts.create_user("other@example.test")
    news = SpecFeeds.feed("https://news.example/feed.xml")
    blog = SpecFeeds.feed("https://blog.example/feed.xml")
    loose = SpecFeeds.feed("https://loose.example/feed.xml")
    folder = Feeds::Folder.create!(user: user, name: "Reading")
    news_sub = SpecFeeds.subscribe(user, news, folder: folder)
    SpecFeeds.subscribe(user, blog, folder: folder)
    SpecFeeds.subscribe(user, loose)
    SpecFeeds.subscribe(other, news)
    now = Time.utc
    # Created out of date order, so neither insertion order nor id order is newest first.
    {
      {news, "n3", 7, false, false}, {news, "n1", 1, false, false}, {loose, "l2", 6, true, false},
      {blog, "b2", 5, true, true}, {loose, "l1", 3, false, false}, {news, "n2", 4, true, true},
      {blog, "b1", 2, false, false},
    }.each do |(feed, title, days, read, starred)|
      SpecFeeds.user_entry(user, entry(feed, title, now - days.days), read: read, starred: starred)
    end
    SpecFeeds.user_entry(other, entry(news, "others", now - 1.hour), starred: true)

    browser = Browser.new.sign_in_as(user)
    titles(browser.get("/unread")).should eq ["n1", "b1", "l1", "n3"]
    titles(browser.get("/starred")).should eq ["n2", "b2"]
    titles(browser.get("/all")).should eq ["n1", "b1", "l1", "n2", "b2", "l2", "n3"]
    titles(browser.get("/feeds/#{news_sub.id}")).should eq ["n1", "n3"]
    titles(browser.get("/feeds/#{news_sub.id}?show=all")).should eq ["n1", "n2", "n3"]
    titles(browser.get("/folders/#{folder.id}")).should eq ["n1", "b1", "n3"]
    titles(browser.get("/folders/#{folder.id}?show=all")).should eq ["n1", "b1", "n2", "b2", "n3"]

    # The filter chips: on feed and folder lists only, the current one marked.
    page = browser.get("/feeds/#{news_sub.id}?show=all").content
    page.should contain %(<a class="chip" href="/feeds/#{news_sub.id}?show=all" aria-current="page">)
    browser.get("/unread").content.should_not contain %(class="chip")
  end

  # Owner-reported after Phase 3.1: a starred card says so outside Starred, read from the list's own
  # rows (no query more); hidden when not starred, so list-state can show it after a star in the reader.
  it "marks starred cards in every list but Starred" do
    user = SpecAccounts.create_user("user@example.test")
    folder = Feeds::Folder.create!(user: user, name: "Reading")
    subscription = SpecFeeds.subscribe(user, SpecFeeds.feed, folder: folder)
    now = Time.utc
    SpecFeeds.user_entry(user, entry(subscription.feed!, "plain", now - 1.hour))
    starred = entry(subscription.feed!, "starred", now - 2.hours)
    SpecFeeds.user_entry(user, starred, starred: true)
    marker = %r{<span class="app-card-star"( hidden)?><svg[^>]*aria-hidden="true"[^>]*>.*?</svg><span class="app-visually-hidden">Starred</span></span>}m
    browser = Browser.new.sign_in_as(user)
    {"/unread", "/all", "/feeds/#{subscription.id}", "/folders/#{folder.id}", "/all/entries/#{starred.id}"}.each do |list|
      page = browser.get(list).content
      page.scan(marker).map { |match| match[1]? ? "hidden" : "shown" }.should eq(["hidden", "shown"]), list
    end
    page = browser.get("/starred")
    titles(page).should eq ["starred"]
    page.content.should_not contain "app-card-star"
  end

  it "answers 404 for another user's feed or folder and for an unknown list" do
    user = SpecAccounts.create_user("user@example.test")
    other = SpecAccounts.create_user("other@example.test")
    folder = Feeds::Folder.create!(user: other, name: "Theirs")
    subscription = SpecFeeds.subscribe(other, SpecFeeds.feed, folder: folder)
    theirs = entry(SpecFeeds.feed("https://theirs.example/feed.xml"), "theirs", Time.utc - 1.hour)
    SpecFeeds.user_entry(other, theirs, starred: true)
    browser = Browser.new.sign_in_as(user)
    {"/feeds/#{subscription.id}", "/folders/#{folder.id}"}.each do |list|
      [{} of String => String, {"Turbo-Frame" => "article_list"}].each do |headers|
        browser.get(list, headers: headers).status.should eq 404
        browser.get("#{list}?show=all", headers: headers).status.should eq 404
      end
    end
    browser.get("/later").status.should eq 404

    # Their entry id as current= adds nothing, on the first page or a later page's frame; their feed
    # and folder answer 404 for a later page too; in the sidebar's path they match nothing.
    mine = SpecFeeds.subscribe(user, SpecFeeds.feed("https://mine.example/feed.xml"))
    SpecFeeds.user_entry(user, entry(mine.feed!, "mine", Time.utc - 2.hours), starred: true)
    cursor = "#{Time.utc.to_unix},#{Int64::MAX}" # before everything
    {"/unread", "/starred", "/all"}.each do |list|
      browser.get("#{list}?current=#{theirs.id}").content.should_not contain "theirs"
      later = browser.get("#{list}?before=#{cursor}&current=#{theirs.id}", headers: {"Turbo-Frame" => "list-after-#{Int64::MAX}"})
      titles(later).should eq ["mine"]
    end
    {"/feeds/#{subscription.id}", "/folders/#{folder.id}"}.each do |list|
      browser.get("#{list}?before=#{cursor}&show=all", headers: {"Turbo-Frame" => "list-after-#{Int64::MAX}"}).status.should eq 404
    end
    {"/feeds/#{subscription.id}", "/folders/#{folder.id}/entries/#{theirs.id}"}.each do |path|
      sidebar = browser.get("/sidebar?path=#{URI.encode_www_form(path)}")
      sidebar.status.should eq 200
      sidebar.content.should_not contain "Theirs"
      sidebar.content.should_not contain %(aria-current="page")
    end
  end

  it "starts Today at midnight in the user's time zone" do
    feed = SpecFeeds.feed
    zones = {"Pacific/Auckland", "America/Los_Angeles"}
    users = zones.map do |zone|
      user = SpecAccounts.create_user("#{zone.downcase.gsub('/', '-')}@example.test")
      user.update!(time_zone: zone)
      SpecFeeds.subscribe(user, feed)
      user
    end
    # At 2026-11-25 12:00 UTC it is 26 Nov 01:00 in Auckland (UTC+13), 25 Nov 04:00 in Los Angeles
    # (UTC-8): Today starts at 11:00 and 08:00 UTC. Worked out by hand, not with Hedgerow::Dates.
    now = Time.utc(2026, 11, 25, 12)
    {11, 8}.flat_map { |hour| [Time.utc(2026, 11, 25, hour), Time.utc(2026, 11, 25, hour) - 1.second] }.each do |time|
      e = entry(feed, time.to_s("%H:%M:%S"), time)
      users.each { |user| SpecFeeds.user_entry(user, e) }
    end
    expected = {["11:00:00"], ["11:00:00", "10:59:59", "08:00:00"]}
    users.zip(expected.to_a).each do |user, titles|
      Reader::Scope.state(user, "today", now).page(nil, nil)[0].map(&.entry!.title).should eq titles
    end

    # /today asks the clock once per request, in the user's zone.
    users.each do |user|
      start = Time.utc.in(Time::Location.load(user.time_zone!)).at_beginning_of_day
      fresh = entry(feed, "fresh #{user.id}", start.to_utc)
      stale = entry(feed, "stale #{user.id}", start.to_utc - 1.second)
      SpecFeeds.user_entry(user, fresh)
      SpecFeeds.user_entry(user, stale)
      shown = titles(Browser.new.sign_in_as(user).get("/today"))
      shown.should contain "fresh #{user.id}"
      shown.should_not contain "stale #{user.id}"
    end
  end

  it "keeps a starred entry of a feed the user left in Starred and All, marked Unsubscribed, without a feed link" do
    user = SpecAccounts.create_user("user@example.test")
    feed = SpecFeeds.feed("https://gone.example/feed.xml", title: "Gone Feed")
    kept = entry(feed, "kept", Time.utc - 1.day)
    SpecFeeds.user_entry(user, kept, starred: true, read: true)
    browser = Browser.new.sign_in_as(user)

    {"/starred", "/all"}.each do |path|
      page = browser.get(path).content
      titles(browser.get(path)).should eq ["kept"]
      page.should contain %(<span class="app-meta-part">Gone Feed</span><span class="app-meta-part">Unsubscribed</span>)
    end
    {"/starred", "/all"}.each do |path|
      reader = browser.get("#{path}/entries/#{kept.id}").content
      reader.should contain %(<div class="reader-source"><span class="app-meta-part">Gone Feed</span><span class="app-meta-part">Unsubscribed</span>)
      reader.should_not contain %(href="/feeds/#{feed.id}")
    end

    # The row is still the user's: its reading actions work from both lists.
    row = -> { user.user_entries.all.get!(entry_id: kept.id) }
    {"/starred", "/all"}.each do |path|
      here = "#{path}/entries/#{kept.id}"
      browser.post("/entries/#{kept.id}/unread", {"next" => here}).headers["Location"].should eq here
      row.call.read?.should be_false
      page = browser.get(path).content
      browser.post("#{path}/mark-read", {"up_to" => page.match!(/name="up_to" value="(\d+)"/)[1]}).status.should eq 302
      row.call.read?.should be_true
    end
    browser.post("/entries/#{kept.id}/unstar", {"next" => "/starred"}).status.should eq 302
    titles(browser.get("/starred")).should be_empty
    browser.post("/entries/#{kept.id}/star", {"next" => "/starred"}).status.should eq 302
    titles(browser.get("/starred")).should eq ["kept"]
  end

  it "runs every list query on an index, seeking to the cursor, without a full scan of user_entries" do
    user = SpecAccounts.create_user("user@example.test")
    feed = SpecFeeds.feed
    folder = Feeds::Folder.create!(user: user, name: "Reading")
    subscription = SpecFeeds.subscribe(user, feed, folder: folder)
    SpecFeeds.subscribe(user, SpecFeeds.feed("https://second.example/feed.xml"), folder: folder)
    at = Time.utc
    row = SpecFeeds.user_entry(user, entry(feed, "one", at))
    SpecFeeds.user_entry(user, entry(feed, "tie", at)) # the cursor also orders over equal timestamps
    cursor = Reader::Scope.key(row)

    scopes = Reader::Scope::STATES.map { |kind| Reader::Scope.state(user, kind) } + [
      Reader::Scope.feed(user, subscription, false), Reader::Scope.feed(user, subscription, true),
      Reader::Scope.folder(user, folder, false), Reader::Scope.folder(user, folder, true),
    ]
    scopes.each do |scope|
      name = "#{scope.kind}#{scope.show_all? ? " (all)" : ""}"
      later = SpecPlans.sql(scope.page_query(cursor), Reader::Scope::PAGE_SIZE)
      older = SpecPlans.sql(scope.next_query(row), 1)
      newer = SpecPlans.sql(scope.previous_query(row), 1)
      {"page" => SpecPlans.sql(scope.page_query, Reader::Scope::PAGE_SIZE), "later page" => later, "next" => older, "previous" => newer}.each do |query, (sql, args)|
        Hedgerow::DB::Dialect.full_scan?(sql, args).should be_false, "#{name} #{query} scans a table: #{sql}"
      end
      {"later page" => {later, '<'}, "next" => {older, '<'}, "previous" => {newer, '>'}}.each do |query, ((sql, args), op)|
        Hedgerow::DB::Dialect.seeks?(sql, args, "published_at", op).should be_true, "#{name} #{query} walks up to its cursor: #{sql}"
      end
      # "Mark all read" (ADR-0028): the page's `up_to` and the UPDATE of UserEntry.mark_all_read!.
      up_to = SpecPlans.maximum_sql(scope.rows, "id")
      mark = SpecPlans.update_sql(scope.rows.filter(read: false, id__lte: row.id), {"read" => true.as(::DB::Any), "updated_at" => Time.utc.as(::DB::Any)})
      {"up_to" => up_to, "mark all read" => mark}.each do |query, (sql, args)|
        Hedgerow::DB::Dialect.full_scan?(sql, args).should be_false, "#{name} #{query} scans a table: #{sql}"
      end
    end
    sql, args = SpecPlans.count_sql(user.user_entries.filter(starred: true))
    Hedgerow::DB::Dialect.full_scan?(sql, args).should be_false
    Hedgerow::DB::Dialect.full_scan?(Feeds::Queries::UNREAD_COUNTS, [user.id]).should be_false
    Hedgerow::DB::Dialect.index_only?(Feeds::Queries::UNREAD_COUNTS, [user.id]).should be_true

    # The checks themselves: a query without the user scans; the cursor written with OR walks.
    Hedgerow::DB::Dialect.full_scan?("SELECT id FROM user_entries WHERE starred = ?", [true]).should be_true
    time, id = cursor
    walking = user.user_entries.order("-published_at", "-id").filter { q(published_at__lt: time) | (q(published_at: time) & q(id__lt: id)) }
    sql, args = SpecPlans.sql(walking, Reader::Scope::PAGE_SIZE)
    Hedgerow::DB::Dialect.seeks?(sql, args, "published_at", '<').should be_false
  end
end
