require "../spec_helper"

# Every route with its full name, the ones in included maps too (`feeds:edit`).
private def path_rules(rules : Array(Marten::Routing::Rule::Base), prefix = "") : Array({String, Marten::Routing::Rule::Path})
  rules.flat_map do |rule|
    case rule
    when Marten::Routing::Rule::Map  then path_rules(rule.map.rules, "#{prefix}#{rule.name}:")
    when Marten::Routing::Rule::Path then [{"#{prefix}#{rule.name}", rule}]
    else                                  [] of {String, Marten::Routing::Rule::Path}
    end
  end
end

describe "CSRF (ADR-0017)" do
  it "answers 403 on every unsafe route without a token" do
    admin = SpecAccounts.create_user("admin@example.test", admin: true)
    member = SpecAccounts.create_user("member@example.test")
    invitation, _ = Accounts::Invitation.issue(admin)
    subscription = SpecFeeds.subscribe(admin, SpecFeeds.feed)
    folder = Feeds::Folder.create!(user: admin, name: "News")
    entry = SpecFeeds.entry(subscription.feed!, "one")
    SpecFeeds.user_entry(admin, entry)

    routes = {
      "sign_in" => "/sign-in", "sign_up" => "/sign-up", "sign_out" => "/sign-out",
      "settings:theme" => "/settings/theme", "settings:locale" => "/settings/locale",
      "settings:time_zone" => "/settings/time-zone", "settings:shortcuts" => "/settings/shortcuts", "settings:password" => "/settings/password",
      "settings:delete_account" => "/settings/delete-account",
      "admin:user_admin" => "/admin/users/#{member.pk}/admin", "admin:user_delete" => "/admin/users/#{member.pk}/delete",
      "admin:invitations" => "/admin/invitations",
      "admin:invitation_revoke" => "/admin/invitations/#{invitation.pk}/revoke",
      "feeds:new" => "/feeds/new", "feeds:edit" => "/feeds/#{subscription.pk}/edit",
      "feeds:refresh" => "/feeds/#{subscription.pk}/refresh", "feeds:unsubscribe" => "/feeds/#{subscription.pk}/unsubscribe",
      "folders:new" => "/folders/new", "folders:edit" => "/folders/#{folder.pk}/edit",
      "folders:delete" => "/folders/#{folder.pk}/delete", "opml:import" => "/opml/import",
      "folders:toggle" => "/folders/#{folder.pk}/toggle", "folders:mark_read" => "/folders/#{folder.pk}/mark-read",
      "feeds:mark_read" => "/feeds/#{subscription.pk}/mark-read", "scopes:mark_read" => "/unread/mark-read",
      "entries:change" => "/entries/#{entry.pk}/star", "entries:full_text" => "/entries/#{entry.pk}/full-text",
    }
    # One route, four changes: each needs the token.
    paths = routes.values + %w(unstar read unread).map { |change| "/entries/#{entry.pk}/#{change}" } +
            %w(starred today all).map { |scope| "/#{scope}/mark-read" }
    unsafe = path_rules(Marten.routes.rules).reject(&.[0].==("assets")).select do |_, rule|
      methods = rule.handler.http_method_names - %w(GET HEAD OPTIONS QUERY TRACE)
      methods.should eq(["POST"]) unless methods.empty?
      !methods.empty?
    end
    unsafe.map(&.[0]).sort.should eq routes.keys.sort

    paths.each do |path|
      browser = Browser.new(csrf: true).sign_in_as(admin)
      browser.get("/settings") # a CSRF cookie, as a real browser would have
      response = browser.post(path, {"theme" => "dark", "admin" => "true", "email" => "admin@example.test", "password" => SpecAccounts::PASSWORD,
                                     "name" => "Renamed", "title" => "Renamed", "url" => "https://example.test/other",
                                     "up_to" => "999999", "collapsed" => "1"})
      response.status.should eq(403), "#{path} answered #{response.status}"
    end

    admin.reload.theme.should eq "system"
    member.reload.admin?.should be_false
    Accounts::Invitation.all.count.should eq 1
    Accounts::User.all.count.should eq 2
    subscription.reload.title.should be_nil
    folder.reload.name.should eq "News"
    folder.collapsed?.should be_false
    admin.user_entries.all.get!(entry_id: entry.pk).read?.should be_false
    admin.user_entries.all.get!(entry_id: entry.pk).starred?.should be_false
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
