require "../../spec_helper"

private def opml(body : String) : String
  %(<?xml version="1.0" encoding="UTF-8"?><opml version="2.0"><head><title>x</title></head><body>#{body}</body></opml>)
end

private def outline(url : String, title : String? = nil, text : String? = nil) : String
  attributes = {"type" => "rss", "xmlUrl" => url, "title" => title, "text" => text}.compact
  "<outline #{attributes.join(" ") { |k, v| %(#{k}="#{HTML.escape(v)}") }}/>"
end

private def folder(name : String, body : String) : String
  %(<outline text="#{name}">#{body}</outline>)
end

private def utf16(text : String) : Bytes
  io = IO::Memory.new
  io.write(Bytes[0xFF, 0xFE])
  io.write(text.encode("UTF-16LE"))
  io.to_slice
end

private def expect_refused(message : String, &) : Nil
  expect_raises(Feeds::Opml::Error, message) { yield }
  Feeds::Feed.all.count.should eq 0
end

private def state(user : Accounts::User)
  user.subscriptions.all.join(:feed, :folder).order(:id).map do |s|
    {s.feed!.url, s.display_title, s.folder.try(&.name)}
  end.sort_by(&.to_s)
end

describe Feeds::Opml do
  it "imports feeds with their folders and titles, fetching nothing" do
    user = SpecAccounts.create_user("user@example.test")
    report = Feeds::Opml.import(user, opml(
      outline("https://a.test/feed", title: "A") +
      folder("News", outline("https://b.test/feed", text: "B") + folder("Deep", outline("https://c.test/rss")))))
    report.imported.should eq 3
    report.skipped.should eq 0
    state(user).should eq [
      {"https://a.test/feed", "A", nil},
      {"https://b.test/feed", "B", "News"},
      {"https://c.test/rss", "c.test", "Deep"}, # no title, no text: the host
    ]
    Feeds::Feed.all.each do |feed|
      feed.last_fetched_at.should be_nil
      feed.next_fetch_at.not_nil!.should be <= Time.utc # due for the worker
    end
    # The names stay until the first fetch, which clears those equal to the publisher's title.
    user.subscriptions.all.order(:id).map(&.title).should eq ["A", "B", nil]
  end

  it "reads a file that starts with a byte order mark" do
    user = SpecAccounts.create_user("user@example.test")
    Feeds::Opml.import(user, "\u{FEFF}" + opml(outline("https://a.test/feed"))).imported.should eq 1
  end

  it "refuses more than 2,000 outlines and more than 3 levels with a message" do
    max = Hedgerow.settings.max_subscriptions
    Hedgerow.settings.max_subscriptions = 5000
    user = SpecAccounts.create_user("user@example.test")
    many = (1..2001).map { |n| outline("https://a.test/#{n}") }.join
    expect_refused("The file has more than 2000 entries.") { Feeds::Opml.import(user, opml(many)) }
    Feeds::Opml.import(user, opml(many[0, many.rindex("<outline").not_nil!])).imported.should eq 2000

    Feeds::Subscription.all.delete(raw: true)
    Feeds::Feed.all.delete(raw: true)
    deep = folder("1", folder("2", folder("3", folder("4", outline("https://a.test/deep")))))
    expect_refused("The file nests folders deeper than 3 levels.") { Feeds::Opml.import(user, opml(deep)) }
  ensure
    Hedgerow.settings.max_subscriptions = max.not_nil!
  end

  it "does not expand entities" do
    user = SpecAccounts.create_user("user@example.test")
    xxe = %(<?xml version="1.0"?><!DOCTYPE opml [<!ENTITY xxe SYSTEM "file:///etc/passwd">]>) +
          %(<opml version="2.0"><body><outline title="&xxe;" xmlUrl="https://a.test/feed"/></body></opml>)
    expect_refused("This is not an OPML file.") { Feeds::Opml.import(user, xxe) }
    # An entity declared in an external DTD: the DTD is never loaded, the reference stays unexpanded.
    dir = File.tempname("hedgerow-xxe")
    Dir.mkdir(dir)
    File.write(File.join(dir, "secret.txt"), "TOP-SECRET")
    File.write(File.join(dir, "x.dtd"), %(<!ENTITY xxe SYSTEM "file://#{dir}/secret.txt">))
    external = %(<?xml version="1.0"?><!DOCTYPE opml SYSTEM "file://#{dir}/x.dtd">) +
               %(<opml version="2.0"><body><outline title="a&xxe;" xmlUrl="https://a.test/feed"/></body></opml>)
    begin
      Feeds::Opml.import(user, external)
    rescue Feeds::Opml::Error
    end
    Feeds::Feed.all.pluck(:title).flatten.join.should_not contain "TOP-SECRET"
    Feeds::Subscription.all.delete(raw: true)
    Feeds::Feed.all.delete(raw: true)
    expect_refused("This is not an OPML file.") { Feeds::Opml.import(user, "<html><body></body></html>") }
  end

  it "decodes the file before it looks for a DTD, so UTF-16 hides no entity" do
    user = SpecAccounts.create_user("user@example.test")
    bomb = %(<?xml version="1.0" encoding="UTF-16"?><!DOCTYPE opml [<!ENTITY x "expanded">]>) +
           %(<opml version="2.0"><body><outline title="&x;" xmlUrl="https://a.test/feed"/></body></opml>)
    expect_refused("This is not an OPML file.") { Feeds::Opml.import(user, String.new(utf16(bomb))) }
  end

  it "reads UTF-16 and a declared ISO-8859-1 file" do
    plain = opml(outline("https://a.test/feed", title: "Grüße"))
    {utf16(plain.sub("UTF-8", "UTF-16")), plain.sub("UTF-8", "ISO-8859-1").encode("ISO-8859-1")}.each_with_index do |bytes, n|
      user = SpecAccounts.create_user("user#{n}@example.test")
      Feeds::Opml.import(user, String.new(bytes)).imported.should eq 1
      state(user).should eq [{"https://a.test/feed", "Grüße", nil}]
    end
  end

  it "checks and counts the outlines below a feed outline too" do
    user = SpecAccounts.create_user("user@example.test")
    nested = %(<outline text="F" xmlUrl="https://a.test/feed">#{folder("2", folder("3", outline("https://b.test/deep")))}</outline>)
    expect_refused("The file nests folders deeper than 3 levels.") { Feeds::Opml.import(user, opml(nested)) }
    many = %(<outline text="F" xmlUrl="https://a.test/feed">#{(1..2000).map { |n| outline("https://a.test/#{n}") }.join}</outline>)
    expect_refused("The file has more than 2000 entries.") { Feeds::Opml.import(user, opml(many)) }
  end

  it "accepts exactly 3 levels and refuses exactly 4" do
    user = SpecAccounts.create_user("user@example.test")
    Feeds::Opml.import(user, opml(folder("1", folder("2", outline("https://a.test/feed"))))).imported.should eq 1
    Feeds::Subscription.all.delete(raw: true)
    Feeds::Feed.all.delete(raw: true)
    expect_refused("The file nests folders deeper than 3 levels.") do
      Feeds::Opml.import(user, opml(folder("1", folder("2", folder("3", outline("https://a.test/feed"))))))
    end
  end

  it "counts an outline with an empty xmlUrl as skipped, not as a folder" do
    user = SpecAccounts.create_user("user@example.test")
    report = Feeds::Opml.import(user, opml(%(<outline text="Broken" xmlUrl=""/>) + outline("https://a.test/feed")))
    {report.imported, report.skipped}.should eq({1, 1})
    user.folders.all.count.should eq 0
  end

  it "keeps an outline's name on a new feed through its first fetch, unless the publisher uses it too" do
    user = SpecAccounts.create_user("user@example.test")
    Feeds::Opml.import(user, opml(outline("https://a.test/feed", title: "My name") + outline("https://b.test/feed", title: "B publisher")))
    {"https://a.test/feed" => "A publisher", "https://b.test/feed" => "B publisher"}.each do |url, title|
      Feeds::Ingest.store(Feeds::Feed.get!(url: url), SpecFeeds.rss(SpecFeeds.item("x"), title: title))
    end
    user.subscriptions.all.join(:feed).order(:id).map(&.display_title).should eq ["My name", "B publisher"]
    user.subscriptions.all.order(:id).map(&.title).should eq ["My name", nil]
  end

  it "subscribes to a gone feed and gives it another try, as Try again does" do
    SpecFeeds.with_fixtures do |server|
      feed = SpecFeeds.feed(server.url("/status/410"), active: false, failure_count: 3, last_error: "gone", next_fetch_at: Time.utc + 1.day)
      user = SpecAccounts.create_user("user@example.test")
      Feeds::Opml.import(user, opml(outline(feed.url!))).imported.should eq 1
      feed.reload
      feed.active?.should be_true
      feed.failure_count.should eq 0
      feed.next_fetch_at.not_nil!.should be <= Time.utc
      Fetching::Worker.new.tick.should eq [feed.pk]
      feed.reload.active?.should be_false # still gone
      user.subscriptions.all.count.should eq 1
    end
  end

  it "counts duplicates, invalid URLs and outlines over the subscription limit as skipped" do
    max = Hedgerow.settings.max_subscriptions
    Hedgerow.settings.max_subscriptions = 3
    user = SpecAccounts.create_user("user@example.test")
    SpecFeeds.subscribe(user, SpecFeeds.feed("https://subscribed.test/feed"))
    report = Feeds::Opml.import(user, opml(
      outline("https://subscribed.test/feed") + outline("https://a.test/feed") + outline("HTTPS://A.test/feed/") +
      outline("javascript:alert(1)") + outline("not a url") + outline("https://b.test/feed") + outline("https://c.test/feed")))
    report.imported.should eq 2
    report.skipped.should eq 5
    user.subscriptions.all.count.should eq 3
  ensure
    Hedgerow.settings.max_subscriptions = max.not_nil!
  end

  it "holds the subscription limit for two imports at the same moment" do
    max = Hedgerow.settings.max_subscriptions
    Hedgerow.settings.max_subscriptions = 2
    user = SpecAccounts.create_user("user@example.test")
    files = %w(a b).map { |name| opml(outline("https://#{name}1.test/feed") + outline("https://#{name}2.test/feed")) }
    reports = [] of Feeds::Opml::Report
    SpecInterleave.run(:opml_ready, -> { reports << Feeds::Opml.import(user, files[0]); nil },
      -> { reports << Feeds::Opml.import(user, files[1]); nil })
    user.subscriptions.all.count.should eq 2
    reports.sum(&.imported).should eq 2
    reports.sum(&.skipped).should eq 2
  ensure
    Hedgerow.settings.max_subscriptions = max.not_nil!
  end

  it "holds the folder limit for two creates at the same moment" do
    user = SpecAccounts.create_user("user@example.test")
    199.times { |n| Feeds::Queries.insert_folder(user.pk!.as(Int64), "Folder #{n}", n, Time.utc) }
    created = [] of Bool
    SpecInterleave.run(:folder_counted, -> { created << !Feeds::Folder.find_or_create(user, "A")[0].nil?; nil },
      -> { created << !Feeds::Folder.find_or_create(user, "B")[0].nil?; nil })
    created.count(true).should eq 1
    Feeds::Folder.filter(user: user).count.should eq 200
  end

  it "with 199 folders creates one of three and imports the other two folders' feeds without one" do
    user = SpecAccounts.create_user("user@example.test")
    199.times { |n| Feeds::Folder.create!(user: user, name: "Folder #{n}", position: n) }
    report = Feeds::Opml.import(user, opml(
      folder("First", outline("https://a.test/feed")) + folder("Second", outline("https://b.test/feed")) +
      folder("Third", outline("https://c.test/feed")) + folder("Folder 3", outline("https://d.test/feed"))))
    report.imported.should eq 4
    report.skipped_folders.should eq ["Second", "Third"]
    user.folders.all.count.should eq 200
    state(user).map(&.[2]).should eq ["First", nil, nil, "Folder 3"]
  end

  it "subscribes to a known feed with its entries and keeps a different title" do
    feed = SpecFeeds.feed("https://a.test/feed", title: "Feed title")
    Feeds::Ingest.store(feed, SpecFeeds.rss(SpecFeeds.item("x"), title: "Feed title"))
    user = SpecAccounts.create_user("user@example.test")
    Feeds::Opml.import(user, opml(outline("https://a.test/feed", title: "Feed title") + outline("https://a.test/feed/", title: "x")))
    user.subscriptions.all.get!.title.should be_nil
    user.user_entries.all.count.should eq 1
  end

  it "exports what imports into a new user as the same subscriptions, folders and titles" do
    ada = SpecAccounts.create_user("ada@example.test")
    news = Feeds::Folder.create!(user: ada, name: "News & Co")
    parsed = Time.utc # fetched feeds: their titles are the publishers'
    SpecFeeds.subscribe(ada, SpecFeeds.feed("https://a.test/feed", title: "A feed", site_url: "https://a.test/", last_parsed_at: parsed))
    SpecFeeds.subscribe(ada, SpecFeeds.feed("https://b.test/feed", title: "B feed", last_parsed_at: parsed), title: "My <B>", folder: news)
    SpecFeeds.subscribe(ada, SpecFeeds.feed("https://c.test/feed", title: "C feed", last_parsed_at: parsed), folder: news)
    Feeds::Folder.create!(user: ada, name: "Empty")

    exported = Feeds::Opml.export(ada)
    exported.should contain %(htmlUrl="https://a.test/")
    exported.should contain %(title="My &lt;B&gt;")
    bob = SpecAccounts.create_user("bob@example.test")
    Feeds::Opml.import(bob, exported).imported.should eq 3
    state(bob).should eq state(ada)
    bob.folders.all.order(:name).pluck(:name).should eq ada.folders.all.order(:name).pluck(:name) # "Empty" too
    bob.subscriptions.all.join(:feed).map { |s| {s.feed!.url, s.title} }.sort_by(&.to_s)
      .should eq ada.subscriptions.all.join(:feed).map { |s| {s.feed!.url, s.title} }.sort_by(&.to_s)
  end
end
