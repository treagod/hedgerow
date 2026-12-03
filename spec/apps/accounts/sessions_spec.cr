require "../../spec_helper"

private def session_row(key : String) : Accounts::Session?
  Accounts::Session.filter(key_digest: Accounts::SessionStore.digest(key)).first
end

private def signed_in?(browser : Browser) : Bool
  browser.get("/settings").status == 200
end

describe "Sessions (ADR-0023)" do
  it "signs in and out, rotating the key at sign-in and deleting the row at sign-out" do
    SpecAccounts.create_user("admin@example.test", admin: true)
    user = SpecAccounts.create_user("user@example.test")

    # An anonymous session with data, as a later phase might write.
    store = Accounts::SessionStore.new(nil)
    store["note"] = "before sign-in"
    store.save
    old_key = store.session_key.not_nil!

    browser = Browser.new
    browser.jar["hedgerow_session"] = old_key
    response = browser.sign_in("User@Example.test")
    response.status.should eq 302
    response.headers["Location"].should eq "/unread"

    new_key = browser.session_key.not_nil!
    new_key.should_not eq old_key
    session_row(old_key).should be_nil
    session_row(new_key).not_nil!.user_id.should eq user.pk
    signed_in?(browser).should be_true

    # Signing in again while signed in rotates again.
    browser.sign_in("user@example.test").status.should eq 302
    browser.session_key.should_not eq new_key
    session_row(new_key).should be_nil

    current = browser.session_key.not_nil!
    out = browser.post("/sign-out")
    out.status.should eq 302
    out.headers["Location"].should eq "/sign-in"
    out.headers["Clear-Site-Data"].should eq %("cache", "storage")
    session_row(current).should be_nil
    browser.session_key.should be_nil
    signed_in?(browser).should be_false
  end

  it "sets the cookie HttpOnly and SameSite=Lax, without Secure in test" do
    SpecAccounts.create_user("user@example.test")
    browser = Browser.new
    response = browser.sign_in("user@example.test")
    cookie = browser.set_cookie("hedgerow_session").not_nil!
    cookie.http_only.should be_true
    cookie.samesite.should eq HTTP::Cookie::SameSite::Lax
    cookie.secure.should be_false
    cookie.path.should eq "/"
  end

  it "stores only the SHA-256 of the cookie value" do
    SpecAccounts.create_user("user@example.test")
    browser = Browser.new
    browser.sign_in("user@example.test")
    key = browser.session_key.not_nil!
    key.size.should eq 43

    rows = Accounts::Session.all.to_a
    rows.size.should eq 1
    Accounts::Session.connection.open do |connection|
      connection.query("SELECT * FROM sessions") do |result|
        result.move_next.should be_true
        result.column_count.times do
          result.read.to_s.should_not contain(key)
        end
      end
    end
    rows.first.key_digest.should eq Digest::SHA256.hexdigest(key)
  end

  it "writes nothing for a visitor who only looks" do
    SpecAccounts.create_user("admin@example.test", admin: true)
    browser = Browser.new
    browser.get("/sign-in").status.should eq 200
    browser.get("/sign-up").status.should eq 200
    Accounts::Session.all.count.should eq 0
    browser.session_key.should be_nil
  end

  it "ignores an expired row and a made-up key" do
    user = SpecAccounts.create_user("user@example.test")
    browser = Browser.new.sign_in_as(user)
    signed_in?(browser).should be_true

    session_row(browser.session_key.not_nil!).not_nil!.update!(expires_at: Time.utc - 1.second)
    response = browser.get("/settings")
    response.status.should eq 302
    response.headers["Location"].should eq "/sign-in"

    made_up = Browser.new
    made_up.jar["hedgerow_session"] = Random::Secure.urlsafe_base64(32)
    made_up.get("/settings").status.should eq 302
    Accounts::Session.filter(user: nil).count.should eq 0
  end

  it "slides the expiry at most once a day" do
    user = SpecAccounts.create_user("user@example.test")
    browser = Browser.new.sign_in_as(user)
    key = browser.session_key.not_nil!
    max_age = Marten.settings.sessions.cookie_max_age.seconds

    # Written an hour ago: no write, no cookie.
    an_hour_ago = Time.utc - 1.hour
    session_row(key).not_nil!.update!(expires_at: an_hour_ago + max_age)
    Accounts::Session.filter(key_digest: Accounts::SessionStore.digest(key)).update(updated_at: an_hour_ago)
    response = browser.get("/settings")
    response.status.should eq 200
    browser.set_cookie("hedgerow_session").should be_nil
    row = session_row(key).not_nil!
    row.updated_at.not_nil!.should be_close(an_hour_ago, 1.second)

    # Written 25 hours ago: one write, cookie sent again, same key.
    a_day_ago = Time.utc - 25.hours
    row.update!(expires_at: a_day_ago + max_age)
    response = browser.get("/settings")
    browser.set_cookie("hedgerow_session").not_nil!.value.should eq key
    session_row(key).not_nil!.expires_at.not_nil!.should be_close(Time.utc + max_age, 5.seconds)

    # And not again on the next request.
    browser.get("/settings")
    browser.set_cookie("hedgerow_session").should be_nil
  end

  it "ends the user's other sessions when the password changes" do
    user = SpecAccounts.create_user("user@example.test")
    other = SpecAccounts.create_user("other@example.test")
    phone = Browser.new
    phone.sign_in("user@example.test")
    laptop = Browser.new
    laptop.sign_in("user@example.test")
    bystander = Browser.new.sign_in_as(other)
    laptop_key = laptop.session_key

    response = laptop.post("/settings/password", {"current_password" => SpecAccounts::PASSWORD, "new_password" => "a brand new passphrase"})
    response.status.should eq 302

    signed_in?(phone).should be_false
    signed_in?(laptop).should be_true
    laptop.session_key.should_not eq laptop_key
    signed_in?(bystander).should be_true
    Accounts::Session.filter(user: user).count.should eq 1
    session_row(laptop_key.not_nil!).should be_nil
  end

  it "writes a due refresh only once across requests that loaded the same expiry" do
    user = SpecAccounts.create_user("user@example.test")
    key = Browser.new.sign_in_as(user).session_key.not_nil!
    session_row(key).not_nil!.update!(expires_at: Time.utc + 28.days)
    first, second = {Accounts::SessionStore.new(key), Accounts::SessionStore.new(key)}
    [first, second].each do |store|
      store["_auth_user_pk"].should eq user.pk.to_s
      store.modified?.should be_true
    end
    first.save
    refreshed = session_row(key).not_nil!
    second.save
    session_row(key).not_nil!.expires_at.should eq refreshed.expires_at
  end

  it "keeps a session deleted when a pending refresh finishes after sign-out" do
    user = SpecAccounts.create_user("user@example.test")
    browser = Browser.new.sign_in_as(user)
    key = browser.session_key.not_nil!
    session_row(key).not_nil!.update!(expires_at: Time.utc + 28.days)
    pending = Accounts::SessionStore.new(key)
    pending["_auth_user_pk"].should eq user.pk.to_s
    pending.modified?.should be_true

    browser.post("/sign-out").status.should eq 302
    pending.save
    session_row(key).should be_nil
  end

  it "keeps a newer password and its sessions when a stale account attempts a change" do
    user = SpecAccounts.create_user("user@example.test")
    stale = Accounts::User.get!(pk: user.pk)
    user.replace_password("newest test password").should be_true
    new_session = Browser.new.sign_in_as(user)
    stale.replace_password("competing test password").should be_false
    user.reload.check_password("newest test password").should be_true
    signed_in?(new_session).should be_true
  end

  it "refuses a wrong current password" do
    user = SpecAccounts.create_user("user@example.test")
    browser = Browser.new.sign_in_as(user)
    response = browser.post("/settings/password", {"current_password" => "not my password", "new_password" => "a brand new passphrase"})
    response.status.should eq 422
    response.content.should contain("The current password is wrong.")
    user.reload.check_password(SpecAccounts::PASSWORD).should be_true
  end

  it "gives the same message for a wrong password and an unknown e-mail, after the same work" do
    SpecAccounts.create_user("user@example.test", admin: true)
    wrong = Browser.new.sign_in("user@example.test", "not the right password")
    unknown = Browser.new.sign_in("nobody@example.test", "not the right password")
    wrong.status.should eq 422
    unknown.status.should eq 422
    message = "The e-mail address or the password is wrong."
    wrong.content.should contain(message)
    unknown.content.should contain(message)
    # Apart from tokens, nonces and the e-mail typed in, the two pages are identical.
    scrub = ->(html : String) { html.gsub(/(value|content|nonce)="[^"]*"/, "") }
    scrub.call(wrong.content).should eq scrub.call(unknown.content)

    browser = Browser.new
    browser.peer = "203.0.113.8"
    known = Time.measure { 2.times { browser.sign_in("user@example.test", "not the right password").status.should eq 422 } }
    dummy = Time.measure { 2.times { browser.sign_in("nobody@example.test", "not the right password").status.should eq 422 } }
    (dummy / known).should be_close(1.0, 0.5)
  end

  it "ends every session with bin/manage set_password" do
    user = SpecAccounts.create_user("user@example.test")
    a = Browser.new.sign_in_as(user)
    b = Browser.new.sign_in_as(user)
    output = IO::Memory.new
    code = Accounts::SetPassword.new(
      options: ["user@example.test"],
      stdin: IO::Memory.new("a brand new passphrase\na brand new passphrase\n"),
      stdout: output, stderr: output, exit_raises: true
    ).handle
    code.should eq 0
    Accounts::Session.filter(user: user).count.should eq 0
    signed_in?(a).should be_false
    signed_in?(b).should be_false
    Browser.new.sign_in("user@example.test", "a brand new passphrase").status.should eq 302
  end
end
