require "../spec_helper"

describe "CSRF (ADR-0017)" do
  it "answers 403 on every unsafe route without a token" do
    admin = SpecAccounts.create_user("admin@example.test", admin: true)
    member = SpecAccounts.create_user("member@example.test")
    invitation, _ = Accounts::Invitation.issue(admin)
    subscription = SpecFeeds.subscribe(admin, SpecFeeds.feed)
    folder = Feeds::Folder.create!(user: admin, name: "News")

    routes = {
      "sign_in" => "/sign-in", "sign_up" => "/sign-up", "sign_out" => "/sign-out",
      "settings_theme" => "/settings/theme", "settings_locale" => "/settings/locale",
      "settings_time_zone" => "/settings/time-zone", "settings_password" => "/settings/password",
      "settings_delete_account" => "/settings/delete-account",
      "admin_user_admin" => "/admin/users/#{member.pk}/admin", "admin_user_delete" => "/admin/users/#{member.pk}/delete",
      "admin_invitations" => "/admin/invitations",
      "admin_invitation_revoke" => "/admin/invitations/#{invitation.pk}/revoke",
      "feed_new" => "/feeds/new", "feed_edit" => "/feeds/#{subscription.pk}/edit",
      "feed_refresh" => "/feeds/#{subscription.pk}/refresh", "feed_unsubscribe" => "/feeds/#{subscription.pk}/unsubscribe",
      "folder_new" => "/folders/new", "folder_edit" => "/folders/#{folder.pk}/edit",
      "folder_delete" => "/folders/#{folder.pk}/delete", "opml_import" => "/opml/import",
    }
    unsafe = Marten.routes.rules.select(Marten::Routing::Rule::Path).reject(&.name.==("assets")).select do |rule|
      methods = rule.handler.http_method_names - %w(GET HEAD OPTIONS QUERY TRACE)
      methods.should eq(["POST"]) unless methods.empty?
      !methods.empty?
    end
    unsafe.map(&.name).sort.should eq routes.keys.sort

    routes.each_value do |path|
      browser = Browser.new(csrf: true).sign_in_as(admin)
      browser.get("/settings") # a CSRF cookie, as a real browser would have
      response = browser.post(path, {"theme" => "dark", "admin" => "true", "email" => "admin@example.test", "password" => SpecAccounts::PASSWORD,
                                     "name" => "Renamed", "title" => "Renamed", "url" => "https://example.test/other"})
      response.status.should eq(403), "#{path} answered #{response.status}"
    end

    admin.reload.theme.should eq "system"
    member.reload.admin?.should be_false
    Accounts::Invitation.all.count.should eq 1
    Accounts::User.all.count.should eq 2
    subscription.reload.title.should be_nil
    folder.reload.name.should eq "News"
    Feeds::Folder.all.count.should eq 1
    Feeds::Subscription.all.count.should eq 1
  end

  it "accepts the token from the form" do
    admin = SpecAccounts.create_user("admin@example.test", admin: true)
    browser = Browser.new(csrf: true).sign_in_as(admin)
    browser.get("/settings")
    browser.post("/settings/theme", {"theme" => "dark", "csrftoken" => browser.csrf_token}).status.should eq 302
    admin.reload.theme.should eq "dark"
  end
end
