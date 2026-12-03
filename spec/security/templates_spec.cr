require "../spec_helper"

TAG       = /<[a-zA-Z](?:[^"'<>]|"[^"]*"|'[^']*')*>/
ATTRIBUTE = /\s+([^\s"'>\/=]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))/

private def attributes(tag : String) : Hash(String, String)
  tag.scan(ATTRIBUTE).to_h do |attribute|
    {attribute[1].downcase, attribute[2]? || attribute[3]? || attribute[4]}
  end
end

private def offending_tags(html : String, nonce : String? = nil) : Array(String)
  html.scan(TAG).map(&.[0]).select do |tag|
    attrs = attributes(tag)
    attrs.keys.any? { |name| name == "style" || name.starts_with?("on") } ||
      (tag.matches?(/\A<script\b/i) && attrs["src"]?.presence.nil? &&
        !(nonce && attrs["type"]? == "importmap" && attrs["nonce"]? == nonce))
  end
end

describe "Templates (ADR-0017)" do
  it "have no style or on… attribute and no inline script in any template file" do
    files = Dir.glob("src/templates/**/*.html") + Dir.glob("src/apps/*/templates/**/*.html")
    files.size.should be > 10
    files.each do |path|
      offending_tags(File.read(path)).should eq([] of String), path
    end
    offending_tags(%(<p style="color: red">)).size.should eq 1
    offending_tags(%(<a href="#" onclick="x()">)).size.should eq 1
    offending_tags(%(<script>alert(1)</script>)).size.should eq 1
    offending_tags(%(<button title=">" ONCLICK = 'action()'>)).size.should eq 1
    offending_tags(%(<script nonce="test"></script>), "test").size.should eq 1
    offending_tags(%(<script type="importmap" nonce="test"></script>), "test").should be_empty
  end

  it "use |safe only in reader/_reader.html (ADR-0010)" do
    files = Dir.glob("src/templates/**/*.html") + Dir.glob("src/apps/*/templates/**/*.html")
    files.select { |path| File.read(path).matches?(/\|\s*safe\b/) }.should eq ["src/apps/reader/templates/reader/_reader.html"]
  end

  it "render pages without them, except the nonce'd importmap" do
    admin = SpecAccounts.create_user("admin@example.test", admin: true)
    SpecAccounts.create_user("member@example.test")
    Accounts::Invitation.issue(admin)
    anonymous = Browser.new
    signed_in = Browser.new.sign_in_as(admin)
    gone = SpecFeeds.subscribe(admin, SpecFeeds.feed(active: false, last_error: "gone", last_fetched_at: Time.utc))
    folder = Feeds::Folder.create!(user: admin, name: "News")
    gone.update!(folder: folder)
    entry = SpecFeeds.entry(gone.feed!, "one", content_html: "<p>One</p>", image_url: "https://cdn.example/a.png")
    SpecFeeds.user_entry(admin, entry, starred: true)
    member = Browser.new.sign_in_as(Accounts::User.get!(email: "member@example.test"))
    pages = [
      signed_in.get("/unread"), signed_in.get("/all/entries/#{entry.pk}"), signed_in.get("/feeds/#{gone.pk}?show=all"),
      signed_in.get("/folders/#{folder.pk}"), signed_in.get("/starred"), member.get("/unread"), member.get("/starred"),
      signed_in.get("/feeds/new"), signed_in.post("/feeds/new", {"url" => ""}), signed_in.get("/feeds/#{gone.pk}/edit"),
      signed_in.get("/folders/new"), signed_in.get("/folders/#{folder.pk}/edit"), signed_in.get("/opml"),
      signed_in.post("/opml/import"),
      anonymous.get("/sign-in"), anonymous.get("/sign-up"), anonymous.get("/offline"),
      anonymous.sign_in("admin@example.test", "wrong password!"),
      signed_in.get("/settings"), signed_in.get("/admin/users"), signed_in.get("/admin/invitations"),
      signed_in.post("/admin/invitations"),
      signed_in.post("/settings/password", {"current_password" => "x", "new_password" => "y"}),
    ]
    pages.each do |response|
      html = response.content
      nonce = html.match!(/<meta name="csp-nonce" content="([^"]+)">/)[1]
      offending_tags(html, nonce).should eq([] of String), response.content[0, 200]
      html.scan(TAG).count { |m| m[0].matches?(/\A<script\b/i) && !attributes(m[0])["src"]?.presence }.should eq 1
    end

    # The sidebar frame alone (ADR-0003) is a fragment without the importmap: no inline script at all.
    sidebar = signed_in.get("/sidebar?path=/unread")
    sidebar.status.should eq 200
    offending_tags(sidebar.content).should eq([] of String)
    sidebar.content.should_not contain "<html"
  end
end
