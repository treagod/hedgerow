require "../../spec_helper"

private def with_registration(mode : String, &)
  previous = Hedgerow.settings.registration
  Hedgerow.settings.registration = mode
  yield
ensure
  Hedgerow.settings.registration = previous.not_nil!
end

private def run_command(klass, args : Array(String), input : String) : {Int32, String}
  output = IO::Memory.new
  code = klass.new(options: args, stdin: IO::Memory.new(input), stdout: output, stderr: output, exit_raises: true).handle
  {code, output.to_s}
end

private def sign_up(browser : Browser, email : String, password = SpecAccounts::PASSWORD, invite : String? = nil)
  data = {"email" => email, "password" => password}
  data["invite"] = invite if invite
  browser.post("/sign-up", data)
end

# 36 two-byte umlauts: 36 characters, 72 bytes.
UMLAUT_72 = "äöüÄÖÜ" * 6

describe "Registration (ADR-0004)" do
  describe "without an admin" do
    it "closes /sign-up in every mode and shows the create_admin hint on both pages" do
      %w(open invite closed).each do |mode|
        with_registration(mode) do
          browser = Browser.new
          [browser.get("/sign-up"), browser.get("/sign-in")].each do |page|
            page.status.should eq 200
            page.content.should contain("This instance is not set up yet")
            page.content.should contain("bin/manage create_admin &lt;email&gt;")
            page.content.should_not contain(%(name="password"))
          end

          response = sign_up(browser, "first@example.test")
          response.status.should eq 403
          Accounts::User.all.count.should eq 0
        end
      end
    end
  end

  describe "with an admin" do
    it "lets anyone sign up in open mode, never as admin, and signs them in" do
      SpecAccounts.create_user("admin@example.test", admin: true)
      with_registration("open") do
        browser = Browser.new
        browser.get("/sign-up").content.should contain(%(name="password"))
        response = sign_up(browser, "  New@Example.TEST ")
        response.status.should eq 302
        response.headers["Location"].should eq "/settings"

        user = Accounts::User.get!(email: "new@example.test")
        user.admin?.should be_false
        browser.get("/settings").status.should eq 200
      end
    end

    it "stays closed with existing users and a valid invitation if no admin exists" do
      admin = SpecAccounts.create_user("admin@example.test", admin: true)
      invitation, token = Accounts::Invitation.issue(admin)
      admin.update!(admin: false)
      %w(open invite closed).each do |mode|
        with_registration(mode) do
          sign_up(Browser.new, "new@example.test", invite: token).status.should eq 403
        end
      end
      Accounts::User.all.count.should eq 1
      admin.reload.admin?.should be_false
      invitation.reload.used_at.should be_nil
    end

    it "refuses a taken e-mail address, in any case" do
      SpecAccounts.create_user("admin@example.test", admin: true)
      with_registration("open") do
        response = sign_up(Browser.new, "ADMIN@example.test")
        response.status.should eq 422
        response.content.should contain("There is already an account with this e-mail address.")
      end
    end

    it "turns a concurrent sign-up for the same address into nil, not a database error" do
      SpecAccounts.create_user("taken@example.test")
      committed = Accounts::User.transaction do
        taken = Accounts::User.new(email: " Taken@Example.test", password: SpecAccounts.password_hash)
        Accounts::Queries.insert_user(taken).should be_nil
        # The conflict did not abort the transaction (PostgreSQL): the next write still works.
        user = Accounts::Queries.insert_user(Accounts::User.new(email: "New@Example.test ", password: SpecAccounts.password_hash)).not_nil!
        user.email.should eq "new@example.test"
        user.time_zone.should eq "UTC"
        user.theme.should eq "system"
        user.admin?.should be_false
        user.created_at.not_nil!.should be_close(Time.utc, 1.minute)
        user.check_password(SpecAccounts::PASSWORD).should be_true
      end
      committed.should be_true
      Accounts::User.filter(email: "taken@example.test").count.should eq 1
      Accounts::User.filter(email: "new@example.test").count.should eq 1
    end

    it "closes sign-up in closed mode and in an unknown mode" do
      SpecAccounts.create_user("admin@example.test", admin: true)
      %w(closed bogus).each do |mode|
        with_registration(mode) do
          browser = Browser.new
          page = browser.get("/sign-up")
          page.content.should contain("Sign-up is closed on this instance.")
          page.content.should_not contain(%(name="password"))
          sign_up(browser, "x-#{mode}@example.test").status.should eq 403
        end
      end
      Accounts::User.all.count.should eq 1
    end

    it "refuses even a valid invitation in closed mode" do
      admin = SpecAccounts.create_user("admin@example.test", admin: true)
      with_registration("closed") do
        invitation, token = Accounts::Invitation.issue(admin)
        sign_up(Browser.new, "invited@example.test", invite: token).status.should eq 403
        invitation.reload.used_at.should be_nil
      end
    end

    describe "in invite mode" do
      it "needs an invitation" do
        SpecAccounts.create_user("admin@example.test", admin: true)
        with_registration("invite") do
          browser = Browser.new
          browser.get("/sign-up").content.should contain("Sign-up needs an invitation link from an admin.")
          sign_up(browser, "nobody@example.test").status.should eq 403
          sign_up(browser, "nobody@example.test", invite: "").status.should eq 403
        end
        Accounts::User.filter(email: "nobody@example.test").exists?.should be_false
      end

      it "accepts a valid invitation once and stores only its SHA-256" do
        admin = SpecAccounts.create_user("admin@example.test", admin: true)
        with_registration("invite") do
          invitation, token = Accounts::Invitation.issue(admin)
          token.size.should eq 43 # 32 bytes, URL-safe base64 without padding
          invitation.reload.token_digest.should eq Digest::SHA256.hexdigest(token)
          Accounts::Invitation.filter(token_digest: token).exists?.should be_false

          browser = Browser.new
          page = browser.get("/sign-up?invite=#{token}")
          page.content.should contain(%(name="invite" value="#{token}"))
          page.content.should contain(%(name="password"))
          sign_up(browser, "invited@example.test", invite: token).status.should eq 302

          invitation.reload
          invitation.used_at.should_not be_nil
          invitation.used_by!.email.should eq "invited@example.test"
          Accounts::User.get!(email: "invited@example.test").admin?.should be_false

          used = Browser.new
          used.get("/sign-up?invite=#{token}").content.should contain("This invitation link is invalid, has expired or has been used.")
          sign_up(used, "second@example.test", invite: token).status.should eq 403
          Accounts::User.filter(email: "second@example.test").exists?.should be_false
        end
      end

      it "refuses an expired, a revoked and an unknown invitation" do
        admin = SpecAccounts.create_user("admin@example.test", admin: true)
        with_registration("invite") do
          expired, expired_token = Accounts::Invitation.issue(admin)
          expired.update!(expires_at: Time.utc - 1.minute)
          revoked, revoked_token = Accounts::Invitation.issue(admin)
          Browser.new.sign_in_as(admin).post("/admin/invitations/#{revoked.pk}/revoke").status.should eq 302

          {expired_token, revoked_token, "made-up-token"}.each_with_index do |token, i|
            browser = Browser.new
            browser.get("/sign-up?invite=#{token}").content.should contain("This invitation link is invalid")
            sign_up(browser, "user#{i}@example.test", invite: token).status.should eq 403
          end
          Accounts::User.all.count.should eq 1
        end
      end

      it "claims only invitations that are still valid after lookup" do
        admin = SpecAccounts.create_user("admin@example.test", admin: true)
        invitation, _ = Accounts::Invitation.issue(admin)
        first = SpecAccounts.create_user("first@example.test")
        invitation.use!(first).should be_true
        invitation.use!(admin).should be_false

        expired, _ = Accounts::Invitation.issue(admin)
        Accounts::Invitation.filter(pk: expired.pk).update(expires_at: Time.utc - 1.second)
        expired.use!(first).should be_false
        expired.reload.used_at.should be_nil

        revoked, _ = Accounts::Invitation.issue(admin)
        Accounts::Invitation.filter(pk: revoked.pk).delete
        revoked.use!(first).should be_false
      end
    end
  end

  describe "bin/manage create_admin" do
    it "creates an admin from --password-stdin" do
      code, output = run_command(Accounts::CreateAdmin, ["Root@Example.test", "--password-stdin"], "#{SpecAccounts::PASSWORD}\n")
      code.should eq 0
      output.should contain("Created admin root@example.test.")
      output.should_not contain(SpecAccounts::PASSWORD)
      admin = Accounts::User.get!(email: "root@example.test")
      admin.admin?.should be_true
      admin.check_password(SpecAccounts::PASSWORD).should be_true
    end

    it "creates an admin from the prompt, asked twice" do
      code, output = run_command(Accounts::CreateAdmin, ["root@example.test"], "#{SpecAccounts::PASSWORD}\n#{SpecAccounts::PASSWORD}\n")
      code.should eq 0
      output.should contain("Password (again): ")
      output.should_not contain(SpecAccounts::PASSWORD)
      Accounts::User.get!(email: "root@example.test").admin?.should be_true
    end

    it "refuses two different passwords and an existing e-mail" do
      run_command(Accounts::CreateAdmin, ["root@example.test"], "#{SpecAccounts::PASSWORD}\nsomething else entirely\n")[0].should eq 1
      SpecAccounts.create_user("root@example.test")
      run_command(Accounts::CreateAdmin, ["ROOT@example.test", "--password-stdin"], "#{SpecAccounts::PASSWORD}\n")[0].should eq 1
      Accounts::User.filter(admin: true).count.should eq 0
    end
  end

  describe "password rules" do
    it "hashes like the standard library and accepts 72 bytes, refuses 73" do
      stdlib = Crypto::Bcrypt::Password.create(SpecAccounts::PASSWORD, cost: 4).to_s
      Accounts::Password.verify(stdlib, SpecAccounts::PASSWORD).should be_true
      Accounts::Password.verify(stdlib, SpecAccounts::PASSWORD + "x").should be_false

      UMLAUT_72.bytesize.should eq 72
      Accounts::Password.problem(UMLAUT_72).should be_nil
      hash = Accounts::Password.hash(UMLAUT_72)
      Accounts::Password.verify(hash, UMLAUT_72).should be_true
      Accounts::Password.verify(hash, UMLAUT_72.rchop).should be_false
      Accounts::Password.problem(UMLAUT_72 + "a").should eq "accounts.password_rules.too_long"
      Accounts::Password.verify(hash, UMLAUT_72 + "a").should be_false
      Accounts::Password.problem("a" * 11).should eq "accounts.password_rules.too_short"
      Accounts::Password.problem("ä" * 12).should be_nil
    end

    it "applies to sign-up" do
      SpecAccounts.create_user("admin@example.test", admin: true)
      with_registration("open") do
        short = sign_up(Browser.new, "short@example.test", "elevenchars")
        short.status.should eq 422
        short.content.should contain("Use at least 12 characters.")

        long = sign_up(Browser.new, "long@example.test", UMLAUT_72 + "a")
        long.status.should eq 422
        long.content.should contain("Use at most 72 bytes.")
        Accounts::User.all.count.should eq 1

        sign_up(Browser.new, "umlauts@example.test", UMLAUT_72).status.should eq 302
        Browser.new.sign_in("umlauts@example.test", UMLAUT_72).status.should eq 302
      end
    end

    it "applies to the password change" do
      user = SpecAccounts.create_user("user@example.test")
      browser = Browser.new.sign_in_as(user)
      {"elevenchars" => "Use at least 12 characters.", UMLAUT_72 + "a" => "Use at most 72 bytes."}.each do |bad, message|
        response = browser.post("/settings/password", {"current_password" => SpecAccounts::PASSWORD, "new_password" => bad})
        response.status.should eq 422
        response.content.should contain(message)
        user.reload.check_password(SpecAccounts::PASSWORD).should be_true
      end
      browser.post("/settings/password", {"current_password" => SpecAccounts::PASSWORD, "new_password" => UMLAUT_72}).status.should eq 302
      user.reload.check_password(UMLAUT_72).should be_true
    end

    it "applies to set_password and create_admin" do
      SpecAccounts.create_user("user@example.test")
      {"elevenchars" => "Use at least 12 characters.", UMLAUT_72 + "a" => "Use at most 72 bytes."}.each do |bad, message|
        code, output = run_command(Accounts::SetPassword, ["user@example.test"], "#{bad}\n#{bad}\n")
        code.should eq 1
        output.should contain(message)
        output.should_not contain(bad)

        code, output = run_command(Accounts::CreateAdmin, ["root@example.test", "--password-stdin"], "#{bad}\n")
        code.should eq 1
        output.should contain(message)
        output.should_not contain(bad)
      end
      Accounts::User.filter(admin: true).exists?.should be_false

      code, output = run_command(Accounts::SetPassword, ["user@example.test"], "#{UMLAUT_72}\n#{UMLAUT_72}\n")
      code.should eq 0
      output.should_not contain(UMLAUT_72)
      Accounts::User.get!(email: "user@example.test").check_password(UMLAUT_72).should be_true
      run_command(Accounts::CreateAdmin, ["root@example.test", "--password-stdin"], "#{UMLAUT_72}\n")[0].should eq 0
      Accounts::User.get!(email: "root@example.test").check_password(UMLAUT_72).should be_true
    end
  end
end
