require "../../spec_helper"

private def upload(browser : Browser, path : String, content : String) : Marten::HTTP::Response
  io = IO::Memory.new
  boundary = "hedgerow-spec-boundary"
  HTTP::FormData.build(io, boundary) do |form|
    form.file("file", IO::Memory.new(content), HTTP::FormData::FileMetadata.new(filename: "subscriptions.opml"))
  end
  browser.post(path, io.to_s, headers: {"Content-Type" => "multipart/form-data; boundary=#{boundary}"})
end

private def signed_in : {Accounts::User, Browser}
  user = SpecAccounts.create_user("user@example.test")
  {user, Browser.new.sign_in_as(user)}
end

describe "Feed and folder pages" do
  it "adds a feed and redirects to its page" do
    SpecFeeds.with_fixtures do |server|
      user, browser = signed_in
      browser.get("/feeds/new").status.should eq 200
      response = browser.post("/feeds/new", {"url" => server.url("/feeds/atom.xml")})
      response.status.should eq 302
      response.headers["Location"].should eq "/feeds/#{user.subscriptions.all.get!.pk}"
    end
  end

  it "offers the feeds discovery found, and subscribes to the chosen one" do
    SpecFeeds.with_fixtures do |server|
      user, browser = signed_in
      response = browser.post("/feeds/new", {"url" => server.url("/discovery/link.html")})
      response.status.should eq 200
      response.content.should contain %(value="#{server.url("/feeds/rss2.xml")}")
      response.content.should contain %(value="#{server.url("/feeds/atom.xml")}")
      browser.post("/feeds/new", {"url" => server.url("/feeds/atom.xml")}).status.should eq 302
      user.subscriptions.all.get!.feed!.url.should eq server.url("/feeds/atom.xml")
    end
  end

  it "shows why a feed cannot be added" do
    _, browser = signed_in
    response = browser.post("/feeds/new", {"url" => "http://10.0.0.1/feed"})
    response.status.should eq 422
    response.content.should contain "This address cannot be used."
    browser.post("/feeds/new", {"url" => ""}).status.should eq 422
    browser.post("/feeds/new", {"url" => "https://example.com:2147483648/feed"}).status.should eq 422
  end

  it "edits the title and folder of a subscription" do
    user, browser = signed_in
    subscription = SpecFeeds.subscribe(user, SpecFeeds.feed(title: "Feed title", last_error: "timeout", last_success_at: Time.utc))
    folder = Feeds::Folder.create!(user: user, name: "News")
    page = browser.get("/feeds/#{subscription.pk}/edit")
    page.status.should eq 200
    page.content.should contain "The server took too long to answer."
    page.content.should contain "Feed title"

    response = browser.post("/feeds/#{subscription.pk}/edit", {"title" => " My name ", "folder_id" => folder.pk.to_s})
    response.headers["Location"].should eq "/feeds/#{subscription.pk}/edit?saved=1"
    subscription.reload
    subscription.title.should eq "My name"
    subscription.folder_id.should eq folder.pk
    browser.get("/feeds/#{subscription.pk}/edit").content.should contain %(<option value="#{folder.pk}" selected>News</option>)

    browser.post("/feeds/#{subscription.pk}/edit", {"title" => "Feed title", "folder_id" => ""}).status.should eq 302
    subscription.reload.title.should be_nil # the feed's own title
    subscription.folder_id.should be_nil

    other = Feeds::Folder.create!(user: SpecAccounts.create_user("other@example.test"), name: "Theirs")
    response = browser.post("/feeds/#{subscription.pk}/edit", {"title" => "", "folder_id" => other.pk.to_s})
    response.status.should eq 422
    response.content.should contain "Choose one of your folders."
    subscription.reload.folder_id.should be_nil
  end

  it "refreshes a feed, and tries a gone one again" do
    user, browser = signed_in
    later = Time.utc + 1.hour
    subscription = SpecFeeds.subscribe(user, SpecFeeds.feed(next_fetch_at: later))
    browser.post("/feeds/#{subscription.pk}/refresh").headers["Location"].should eq "/feeds/#{subscription.pk}/edit?saved=refresh"
    subscription.feed!.reload.next_fetch_at.not_nil!.should be <= Time.utc

    gone = SpecFeeds.subscribe(user, SpecFeeds.feed("https://gone.test/feed", active: false, failure_count: 4,
      last_error: "gone", last_fetched_at: Time.utc(2026, 11, 1, 9), next_fetch_at: later))
    page = browser.get("/feeds/#{gone.pk}/edit").content
    page.should contain "This feed is gone (since #{I18n.l(Time.utc(2026, 11, 1, 9), format: :long)})."
    page.should contain "Try again"
    browser.post("/feeds/#{gone.pk}/refresh").status.should eq 302
    feed = gone.feed!.reload
    feed.active?.should be_true
    feed.failure_count.should eq 0
    feed.next_fetch_at.not_nil!.should be <= Time.utc
  end

  it "tries a feed the worker found gone again, and the next tick fetches it" do
    SpecFeeds.with_fixtures do |server|
      user, browser = signed_in
      subscription = SpecFeeds.subscribe(user, SpecFeeds.feed(server.url("/status/410")))
      Fetching::Worker.new.tick.should eq [subscription.feed_id]
      subscription.feed!.reload.active?.should be_false
      browser.get("/feeds/#{subscription.pk}/edit").content.should contain "Try again"
      browser.post("/feeds/#{subscription.pk}/refresh").status.should eq 302
      browser.get("/feeds/#{subscription.pk}/edit?saved=refresh").content.should contain "usually within a minute"
      Fetching::Worker.new.tick.should eq [subscription.feed_id]
      server.request_count("/status/410").should eq 2
    end
  end

  it "unsubscribes" do
    user, browser = signed_in
    subscription = SpecFeeds.subscribe(user, SpecFeeds.feed)
    browser.get("/feeds/#{subscription.pk}/edit").content.should contain "popovertarget=\"unsubscribe-confirm\""
    browser.post("/feeds/#{subscription.pk}/unsubscribe").headers["Location"].should eq "/"
    user.subscriptions.all.exists?.should be_false
  end

  it "creates, renames and deletes folders; a deleted folder's feeds stay" do
    user, browser = signed_in
    browser.get("/folders/new").status.should eq 200
    response = browser.post("/folders/new", {"name" => " News "})
    folder = user.folders.all.get!(name: "News")
    response.headers["Location"].should eq "/folders/#{folder.pk}"
    response = browser.post("/folders/new", {"name" => "News"})
    response.status.should eq 422
    response.content.should contain "You already have a folder with this name."

    Feeds::Folder.create!(user: user, name: "Other")
    browser.get("/folders/#{folder.pk}/edit").status.should eq 200
    browser.post("/folders/#{folder.pk}/edit", {"name" => "Other"}).status.should eq 422
    browser.post("/folders/#{folder.pk}/edit", {"name" => "Daily"}).headers["Location"].should eq "/folders/#{folder.pk}/edit?saved=1"
    folder.reload.name.should eq "Daily"

    subscription = SpecFeeds.subscribe(user, SpecFeeds.feed, folder: folder)
    browser.post("/folders/#{folder.pk}/delete").headers["Location"].should eq "/"
    user.folders.all.filter(pk: folder.pk).exists?.should be_false
    subscription.reload.folder_id.should be_nil
  end

  it "refuses the 201st folder" do
    user, browser = signed_in
    200.times { |n| Feeds::Folder.create!(user: user, name: "Folder #{n}") }
    response = browser.post("/folders/new", {"name" => "One more"})
    response.status.should eq 422
    response.content.should contain "You have 200 folders, the most there can be."
    user.folders.all.count.should eq 200
  end

  it "imports an uploaded OPML file and exports the subscriptions" do
    user, browser = signed_in
    browser.get("/opml").status.should eq 200
    opml = %(<?xml version="1.0"?><opml version="2.0"><body><outline text="News">) +
           %(<outline title="A" xmlUrl="https://a.test/feed"/><outline xmlUrl="ftp://bad"/></outline></body></opml>)
    response = upload(browser, "/opml/import", opml)
    response.status.should eq 200
    response.content.should contain "Imported feeds: 1"
    response.content.should contain "Skipped (already subscribed, invalid or over the limit): 1"
    user.subscriptions.all.get!.folder!.name.should eq "News"

    response = upload(browser, "/opml/import", "<html></html>")
    response.status.should eq 422
    response.content.should contain "This is not an OPML file."
    browser.post("/opml/import").status.should eq 422

    export = browser.get("/opml/export")
    export.status.should eq 200
    export.content_type.should eq "application/xml; charset=utf-8"
    export.headers["Content-Disposition"].should eq %(attachment; filename="hedgerow.opml")
    export.content.should contain %(xmlUrl="https://a.test/feed")
    browser.get("/settings").content.should contain %(href="/opml/export")
  end

  it "answers 404 for another user's subscription or folder" do
    user, browser = signed_in
    other = SpecAccounts.create_user("other@example.test")
    subscription = SpecFeeds.subscribe(other, SpecFeeds.feed)
    folder = Feeds::Folder.create!(user: other, name: "Theirs")
    {"/feeds/#{subscription.pk}/edit", "/folders/#{folder.pk}/edit"}.each { |path| browser.get(path).status.should eq(404), path }
    {"/feeds/#{subscription.pk}/edit", "/feeds/#{subscription.pk}/refresh", "/feeds/#{subscription.pk}/unsubscribe",
     "/folders/#{folder.pk}/edit", "/folders/#{folder.pk}/delete"}.each do |path|
      browser.post(path, {"title" => "Mine", "name" => "Mine"}).status.should eq(404), path
    end
    subscription.reload.title.should be_nil
    folder.reload.name.should eq "Theirs"
    other.subscriptions.all.count.should eq 1
    user.subscriptions.all.count.should eq 0
  end
end
