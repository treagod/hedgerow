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

    # Saved in the dialog: back to the feed's list, which shows the new name and folder.
    response = browser.post("/feeds/#{subscription.pk}/edit", {"title" => "Dialog", "folder_id" => folder.pk.to_s}, headers: {"Turbo-Frame" => "modal"})
    response.headers["Location"].should eq "/feeds/#{subscription.pk}"
    subscription.reload.title.should eq "Dialog"
    subscription.folder_id.should eq folder.pk
    browser.post("/feeds/#{subscription.pk}/edit", {"title" => "Feed title", "folder_id" => ""}).status.should eq 302

    other = Feeds::Folder.create!(user: SpecAccounts.create_user("other@example.test"), name: "Theirs")
    response = browser.post("/feeds/#{subscription.pk}/edit", {"title" => "", "folder_id" => other.pk.to_s})
    response.status.should eq 422
    response.content.should contain "Choose one of your folders."
    subscription.reload.folder_id.should be_nil
  end

  it "saves the Full text setting (ADR-0012), re-checks the feed's entries, and refuses other values" do
    user, browser = signed_in
    feed = SpecFeeds.feed(title: "Feed title")
    subscription = SpecFeeds.subscribe(user, feed)
    long = SpecFeeds.entry(feed, "long", url: "https://example.test/long", content_html: "<p>#{"x" * 1200}</p>")
    page = browser.get("/feeds/#{subscription.pk}/edit").content
    page.should contain %(<option value="auto" selected>When the feed sends only a summary</option>)
    page.should contain %(<option value="never">Never</option>)

    browser.post("/feeds/#{subscription.pk}/edit", {"title" => "", "folder_id" => "", "full_text" => "always"}).status.should eq 302
    subscription.reload.full_text.should eq "always"
    long.reload.extraction_status.should eq "pending"
    browser.get("/feeds/#{subscription.pk}/edit").content.should contain %(<option value="always" selected>Always</option>)

    browser.post("/feeds/#{subscription.pk}/edit", {"title" => "", "folder_id" => ""}).status.should eq 302 # no field: unchanged
    subscription.reload.full_text.should eq "always"

    response = browser.post("/feeds/#{subscription.pk}/edit", {"title" => "", "folder_id" => "", "full_text" => "sometimes"})
    response.status.should eq 422
    response.content.should contain "Choose one of the options."
    subscription.reload.full_text.should eq "always"

    browser.post("/feeds/#{subscription.pk}/edit", {"title" => "", "folder_id" => "", "full_text" => "never"}).status.should eq 302
    long.reload.extraction_status.should eq "none"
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

  it "unsubscribes after a confirmation page" do
    user, browser = signed_in
    subscription = SpecFeeds.subscribe(user, SpecFeeds.feed)
    browser.get("/feeds/#{subscription.pk}/edit").content.should_not contain "/unsubscribe" # its own dialog, from the list header
    browser.get("/feeds/#{subscription.pk}").content.should contain %(href="/feeds/#{subscription.pk}/unsubscribe" aria-label="Unsubscribe" data-turbo-frame="modal")
    confirm = browser.get("/feeds/#{subscription.pk}/unsubscribe")
    confirm.status.should eq 200
    confirm.content.should contain %(action="/feeds/#{subscription.pk}/unsubscribe")
    confirm.content.should contain %(href="/feeds/#{subscription.pk}") # Cancel, back to the list
    browser.get("/feeds/#{subscription.pk}/unsubscribe", headers: {"Turbo-Frame" => "modal"}).content.should contain %(formmethod="dialog")
    user.subscriptions.all.exists?.should be_true # GET only asks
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
    # Renamed in the dialog: back to the folder's list, which shows the new name.
    response = browser.post("/folders/#{folder.pk}/edit", {"name" => "Morning"}, headers: {"Turbo-Frame" => "modal"})
    response.headers["Location"].should eq "/folders/#{folder.pk}"
    folder.reload.name.should eq "Morning"

    subscription = SpecFeeds.subscribe(user, SpecFeeds.feed, folder: folder)
    browser.get("/folders/#{folder.pk}/edit").content.should_not contain "/delete" # its own dialog, from the list header
    browser.get("/folders/#{folder.pk}").content.should contain %(href="/folders/#{folder.pk}/delete" aria-label="Delete folder" data-turbo-frame="modal")
    confirm = browser.get("/folders/#{folder.pk}/delete")
    confirm.status.should eq 200
    confirm.content.should contain %(action="/folders/#{folder.pk}/delete")
    confirm.content.should contain %(href="/folders/#{folder.pk}") # Cancel, back to the list
    user.folders.all.filter(pk: folder.pk).exists?.should be_true  # GET only asks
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

  it "answers a `modal` frame request with the form in a dialog, the page with the sidebar otherwise" do
    user = SpecAccounts.create_user("ada@example.test")
    browser = Browser.new.sign_in_as(user)
    subscription = SpecFeeds.subscribe(user, SpecFeeds.feed)
    folder = Feeds::Folder.create!(user: user, name: "News")
    {"/feeds/new", "/folders/new", "/opml", "/feeds/#{subscription.pk}/edit", "/feeds/#{subscription.pk}/unsubscribe",
     "/folders/#{folder.pk}/edit", "/folders/#{folder.pk}/delete"}.each do |path|
      response = browser.get(path)
      response.status.should eq(200), path
      response.headers["Vary"]?.to_s.should contain("Turbo-Frame") # one URL, two answers: caches must keep both
      response.headers["Cache-Control"].should eq "no-store"
      page = response.content
      page.should contain(%(<turbo-frame id="sidebar"))
      page.should contain(%(<turbo-frame id="modal"))
      page.should_not contain("<dialog")

      response = browser.get(path, headers: {"Turbo-Frame" => "modal"})
      response.headers["Vary"]?.to_s.should contain("Turbo-Frame")
      response.headers["Cache-Control"].should eq "no-store"
      frame = response.content
      frame.should contain(%(<dialog class="app-modal"))
      frame.should_not contain(%(<turbo-frame id="sidebar"))
      frame.should_not contain("<html")
    end
    # In the dialog Turbo renders the feed choice and the OPML report (200); on the page it cannot.
    browser.get("/feeds/new").content.should contain(%(data-turbo="false"))
    browser.get("/feeds/new", headers: {"Turbo-Frame" => "modal"}).content.should_not contain(%(data-turbo="false"))
    browser.get("/opml").content.should_not contain("/opml/export")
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

  it "collapses a folder without undoing a rename saved in the meantime" do
    user, browser = signed_in
    folder = Feeds::Folder.create!(user: user, name: "Reading")
    SpecInterleave.run(at: :folder_toggling,
      first: -> { browser.post("/folders/#{folder.pk}/toggle", {"collapsed" => "1", "next" => "/unread"}).status.should eq 302 },
      second: -> { user.folders.filter(pk: folder.pk).update(name: "Morning", updated_at: Time.utc); nil })
    folder = user.folders.get!(pk: folder.pk)
    folder.name.should eq "Morning"
    folder.collapsed?.should be_true
  end

  it "remembers a collapsed folder on the server; the sidebar renders it closed" do
    user, browser = signed_in
    folder = Feeds::Folder.create!(user: user, name: "Reading")
    SpecFeeds.subscribe(user, SpecFeeds.feed(title: "Inside"), folder: folder)
    page = browser.get("/unread").content
    page.should contain %(<input type="hidden" name="collapsed" value="1">)
    page.should contain %(id="folder-toggle-#{folder.pk}" aria-expanded="true" aria-controls="folder-feeds-#{folder.pk}")
    page.should contain %(<div class="app-folder-feeds" id="folder-feeds-#{folder.pk}">)

    # Sent twice (a replay), the state stays; back to the page the form came from.
    2.times do
      response = browser.post("/folders/#{folder.pk}/toggle", {"collapsed" => "1", "next" => "/all"})
      response.headers["Location"].should eq "/all"
      folder.reload.collapsed?.should be_true
    end
    {"/unread", "/sidebar?path=%2Funread", "/settings"}.each do |path|
      page = browser.get(path).content
      page.should contain %(aria-expanded="false" aria-controls="folder-feeds-#{folder.pk}")
      page.should contain %(<div class="app-folder-feeds" id="folder-feeds-#{folder.pk}" hidden>)
      page.should contain %(<input type="hidden" name="collapsed" value="0">)
    end
    browser.get("/sidebar?path=%2Fall").content.should contain %(<input type="hidden" name="next" value="/all">)

    browser.post("/folders/#{folder.pk}/toggle", {"collapsed" => "0", "next" => "//evil.example"}).headers["Location"].should eq "/"
    folder.reload.collapsed?.should be_false
    {"", "yes", "2"}.each do |value|
      browser.post("/folders/#{folder.pk}/toggle", {"collapsed" => value}).status.should eq 400
    end
    browser.post("/folders/#{folder.pk}/toggle").status.should eq 400
    folder.reload.collapsed?.should be_false
  end

  it "answers 404 for another user's subscription or folder" do
    user, browser = signed_in
    other = SpecAccounts.create_user("other@example.test")
    subscription = SpecFeeds.subscribe(other, SpecFeeds.feed)
    folder = Feeds::Folder.create!(user: other, name: "Theirs")
    {"/feeds/#{subscription.pk}/edit", "/feeds/#{subscription.pk}/unsubscribe", "/folders/#{folder.pk}/edit", "/folders/#{folder.pk}/delete"}.each do |path|
      browser.get(path).status.should eq(404), path
      browser.get(path, headers: {"Turbo-Frame" => "modal"}).status.should eq(404), path
    end
    {"/feeds/#{subscription.pk}/edit", "/feeds/#{subscription.pk}/refresh", "/feeds/#{subscription.pk}/unsubscribe",
     "/folders/#{folder.pk}/edit", "/folders/#{folder.pk}/delete", "/folders/#{folder.pk}/toggle"}.each do |path|
      browser.post(path, {"title" => "Mine", "name" => "Mine", "collapsed" => "1"}).status.should eq(404), path
    end
    subscription.reload.title.should be_nil
    folder.reload.name.should eq "Theirs"
    folder.collapsed?.should be_false
    other.subscriptions.all.count.should eq 1
    user.subscriptions.all.count.should eq 0
  end
end
