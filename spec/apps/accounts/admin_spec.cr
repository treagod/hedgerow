require "../../spec_helper"

describe "Admin pages (ADR-0004)" do
  it "answers 404 on /admin to everyone but admins" do
    admin = SpecAccounts.create_user("admin@example.test", admin: true)
    member = SpecAccounts.create_user("member@example.test")
    invitation, _ = Accounts::Invitation.issue(admin)
    paths = ["/admin/users", "/admin/invitations", "/admin", "/admin/nothing"]
    posts = ["/admin/users/#{admin.pk}/admin", "/admin/users/#{admin.pk}/delete", "/admin/invitations",
             "/admin/invitations/#{invitation.pk}/revoke"]

    [Browser.new, Browser.new.sign_in_as(member)].each do |browser|
      paths.each { |path| browser.get(path).status.should eq 404 }
      posts.each { |path| browser.post(path, {"admin" => "false"}).status.should eq 404 }
    end
    admin.reload.admin?.should be_true
    Accounts::Invitation.all.map(&.pk).should eq [invitation.pk]

    browser = Browser.new.sign_in_as(admin)
    users = browser.get("/admin/users")
    users.status.should eq 200
    users.content.should contain("member@example.test")
    browser.get("/admin/invitations").status.should eq 200
  end

  it "answers 404 for a record id beyond Int64 and keeps revoking idempotent" do
    admin = SpecAccounts.create_user("admin@example.test", admin: true)
    browser = Browser.new.sign_in_as(admin)
    {Int64::MAX.to_u64 + 1, "#{UInt64::MAX}0"}.each do |beyond|
      ["/admin/users/#{beyond}/admin", "/admin/users/#{beyond}/delete", "/admin/invitations/#{beyond}/revoke"].each do |path|
        browser.post(path, {"admin" => "true"}).status.should eq 404
      end
    end
    browser.post("/admin/users/#{Int64::MAX}/delete").status.should eq 404
    browser.post("/admin/invitations/#{Int64::MAX}/revoke").headers["Location"].should eq "/admin/invitations"
  end

  it "pages through users and invitations, 50 at a time" do
    admin = SpecAccounts.create_user("admin@example.test", admin: true)
    50.times { |i| SpecAccounts.create_user("user#{i.to_s.rjust(2, '0')}@example.test") }
    51.times { Accounts::Invitation.issue(admin) }
    browser = Browser.new.sign_in_as(admin)

    first = browser.get("/admin/users").content
    first.should contain("user48@example.test")
    first.should_not contain("user49@example.test")
    first.should contain(%(href="?page=2" rel="next"))
    first.should_not contain(%(rel="prev"))
    first.should contain("Page 1 of 2")
    second = browser.get("/admin/users?page=2").content
    second.should contain("user49@example.test")
    second.should_not contain("user48@example.test")
    second.should contain(%(href="?page=1" rel="prev"))
    browser.get("/admin/users?page=2", headers: {"Accept-Language" => "de"}).content.should contain("Seite 2 von 2")
    {"0", "-1", "x", ""}.each { |bad| browser.get("/admin/users?page=#{bad}").content.should contain("Page 1 of 2") }
    browser.get("/admin/users?page=99").content.should contain("Page 2 of 2")

    browser.get("/admin/invitations").content.scan(%r{admin/invitations/\d+/revoke}).size.should eq 50
    browser.get("/admin/invitations?page=2").content.scan(%r{admin/invitations/\d+/revoke}).size.should eq 1
    browser.get("/admin/invitations?page=2").content.should contain(%(href="?page=1" rel="prev"))
  end

  it "makes and unmakes admins, but never removes the last one" do
    admin = SpecAccounts.create_user("admin@example.test", admin: true)
    member = SpecAccounts.create_user("member@example.test")
    browser = Browser.new.sign_in_as(admin)

    last = browser.post("/admin/users/#{admin.pk}/admin", {"admin" => "false"})
    last.headers["Location"].should eq "/admin/users?error=last_admin"
    admin.reload.admin?.should be_true
    browser.get("/admin/users?error=last_admin").content.should contain("The last admin cannot lose the role or be deleted.")

    browser.post("/admin/users/#{admin.pk}/delete").status.should eq 404 # own account: /settings
    Accounts::User.filter(pk: admin.pk).exists?.should be_true

    browser.post("/admin/users/#{member.pk}/admin", {"admin" => "true"}).headers["Location"].should eq "/admin/users"
    member.reload.admin?.should be_true

    # With two admins one may step down; the other is then the last.
    browser.post("/admin/users/#{admin.pk}/admin", {"admin" => "false"}).headers["Location"].should eq "/settings"
    admin.reload.admin?.should be_false
    browser.get("/admin/users").status.should eq 404

    other = Browser.new.sign_in_as(member)
    other.post("/admin/users/#{member.pk}/admin", {"admin" => "false"}).headers["Location"].should eq "/admin/users?error=last_admin"
    member.reload.admin?.should be_true
  end

  it "refuses to delete the last admin through DeleteUser" do
    admin = SpecAccounts.create_user("admin@example.test", admin: true)
    second = SpecAccounts.create_user("second@example.test", admin: true)
    Browser.new.sign_in_as(second).post("/admin/users/#{admin.pk}/delete").headers["Location"].should eq "/admin/users"
    Accounts::DeleteUser.call(second).should be_false
    Accounts::User.filter(pk: second.pk).exists?.should be_true
  end

  it "checks the current admin role before allowing a deletion" do
    first = SpecAccounts.create_user("admin@example.test", admin: true)
    member = SpecAccounts.create_user("member@example.test")
    stale = Accounts::User.get!(pk: member.pk)
    member.update!(admin: true)
    Accounts::DeleteUser.call(first).should be_true

    Accounts::DeleteUser.call(stale).should be_false
    member.reload.admin?.should be_true
  end

  it "keeps the role on invalid input and explains it in either language" do
    admin = SpecAccounts.create_user("admin@example.test", admin: true)
    second = SpecAccounts.create_user("second@example.test", admin: true)
    browser = Browser.new.sign_in_as(admin)
    {"en" => "Choose whether the user should be an admin.",
     "de" => "Wähle aus, ob das Konto die Admin-Rolle haben soll."}.each do |locale, message|
      response = browser.post("/admin/users/#{second.pk}/admin", {"admin" => "invalid"}, headers: {"Accept-Language" => locale})
      response.status.should eq 422
      response.content.should eq message
      second.reload.admin?.should be_true
    end
  end

  it "creates an invitation, shows its link once, and revokes it" do
    admin = SpecAccounts.create_user("admin@example.test", admin: true)
    browser = Browser.new.sign_in_as(admin)
    response = browser.post("/admin/invitations")
    response.status.should eq 200
    token = response.content.match!(%r{value="http://127\.0\.0\.1/sign-up\?invite=([A-Za-z0-9_-]{43})"})[1]

    invitation = Accounts::Invitation.all.first.not_nil!
    invitation.token_digest.should eq Digest::SHA256.hexdigest(token)
    invitation.created_by_id.should eq admin.pk
    invitation.expires_at.not_nil!.should be_close(Time.utc + 7.days, 1.minute)

    listing = browser.get("/admin/invitations").content
    listing.should_not contain(token)
    listing.should contain("Active")
    german = browser.get("/admin/invitations", headers: {"Accept-Language" => "de"}).content
    german.should contain("Aktiv")
    german.should_not contain(listing.match!(/<td[^>]*>([^<]+)<\/td>/)[1])

    browser.post("/admin/invitations/#{invitation.pk}/revoke").headers["Location"].should eq "/admin/invitations"
    Accounts::Invitation.all.count.should eq 0
    Accounts::Invitation.find_valid(token).should be_nil
  end
end
