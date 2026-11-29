require "../spec_helper"

private def throttled?(response) : Bool
  return false unless response.status == 429

  response.headers["Retry-After"].to_i.should be > 0
  response.content.should contain("Too many attempts")
  true
end

# The first requests reach the handler and the last one hits the limit.
private def expect_limit(count : Int32, &) : Nil
  count.times do |i|
    response = yield i
    blocked = i == count - 1
    throttled?(response).should eq blocked
    {403, 404, 422}.includes?(response.status).should be_true unless blocked
  end
end

describe "Rate limits (ADR-0017)" do
  # Mid-window and frozen, so a run never straddles a window boundary.
  around_each do |example|
    settings = Marten.settings.throttle.as(MartenThrottle::Settings)
    now = Time.utc(2026, 11, 20, 12, 30, 30)
    settings.clock = -> : Time { now }
    example.run
  ensure
    settings.try(&.clock = -> : Time { Time.utc })
  end

  it "configures the ADR limits and weighted sliding counters for every key" do
    rules = Marten.settings.throttle.as(MartenThrottle::Settings).rules
    rules.to_h { |rule| {rule.name, {rule.limit, rule.window}} }.should eq({
      "sign_in_address" => {5, 1.minute}, "sign_in_email" => {10, 15.minutes},
      "sign_up_address" => {5, 10.minutes},
      "password_user" => {5, 15.minutes}, "password_address" => {5, 15.minutes},
      "delete_account_user" => {5, 15.minutes}, "delete_account_address" => {5, 15.minutes},
      "feed_new_user" => {30, 10.minutes}, "feed_new_address" => {30, 10.minutes},
      "opml_import_user" => {30, 10.minutes}, "opml_import_address" => {30, 10.minutes},
      "full_text_user" => {30, 10.minutes}, "full_text_address" => {30, 10.minutes},
      "image_user" => {600, 1.minute}, "image_address" => {600, 1.minute},
    })
    rules.all?(&.strategy.==(MartenThrottle::StrategyName::SlidingWindow)).should be_true
  end

  it "limits sign-in to 5 a minute per client address" do
    SpecAccounts.create_user("admin@example.test", admin: true)
    browser = Browser.new
    expect_limit(6) { |i| browser.sign_in("user#{i}@example.test", "wrong password!") }
    browser.peer = "198.51.100.8"
    throttled?(browser.sign_in("user@example.test", "wrong password!")).should be_false
  end

  it "limits sign-in to 10 per 15 minutes per submitted e-mail, from any address" do
    SpecAccounts.create_user("admin@example.test", admin: true)
    browser = Browser.new
    expect_limit(11) do |i|
      browser.peer = "203.0.113.#{i + 1}"
      browser.sign_in(i.even? ? "Victim@example.test" : "victim@example.test ", "wrong password!")
    end
    browser.peer = "203.0.113.99"
    throttled?(browser.sign_in("someone-else@example.test", "wrong password!")).should be_false
  end

  it "limits sign-up to 5 per 10 minutes per client address" do
    SpecAccounts.create_user("admin@example.test", admin: true)
    browser = Browser.new
    expect_limit(6) { |i| browser.post("/sign-up", {"email" => "new#{i}@example.test", "password" => "short"}) }
    browser.peer = "198.51.100.8"
    throttled?(browser.post("/sign-up", {"email" => "new@example.test", "password" => "short"})).should be_false
  end

  {"/settings/password", "/settings/delete-account"}.each do |path|
    data = {"current_password" => "wrong password!", "new_password" => "short", "password" => "wrong password!"}

    it "limits #{path} to 5 per 15 minutes per user, from any address" do
      SpecAccounts.create_user("admin@example.test", admin: true)
      user = SpecAccounts.create_user("user@example.test")
      browser = Browser.new.sign_in_as(user)
      expect_limit(6) do |i|
        browser.peer = "203.0.113.#{i + 1}"
        browser.post(path, data)
      end

      other = Browser.new.sign_in_as(SpecAccounts.create_user("other@example.test"))
      other.peer = "203.0.113.50"
      throttled?(other.post(path, data)).should be_false
    end

    it "limits #{path} to 5 per 15 minutes per address, for any user" do
      SpecAccounts.create_user("admin@example.test", admin: true)
      expect_limit(6) do |i|
        Browser.new.sign_in_as(SpecAccounts.create_user("user#{i}@example.test")).post(path, data)
      end
    end
  end

  # Each can cause outbound requests; invalid input (and an entry the user does not have) answers
  # 422 or 404 without one.
  {"/feeds/new" => {"url" => "ftp://example.test/feed"}, "/opml/import" => {} of String => String,
   "/entries/999999/full-text" => {} of String => String}.each do |path, data|
    it "limits #{path} to 30 per 10 minutes per user, from any address" do
      SpecAccounts.create_user("admin@example.test", admin: true)
      browser = Browser.new.sign_in_as(SpecAccounts.create_user("user@example.test"))
      expect_limit(31) do |i|
        browser.peer = "203.0.113.#{i + 1}"
        browser.post(path, data)
      end

      other = Browser.new.sign_in_as(SpecAccounts.create_user("other@example.test"))
      other.peer = "203.0.113.50"
      throttled?(other.post(path, data)).should be_false
    end

    it "limits #{path} to 30 per 10 minutes per address, for any user" do
      SpecAccounts.create_user("admin@example.test", admin: true)
      expect_limit(31) do |i|
        Browser.new.sign_in_as(SpecAccounts.create_user("user#{i}@example.test")).post(path, data)
      end
    end
  end

  # A valid-looking proxy path with a wrong signature: 404 without an outbound request.
  image = "/img/AAAAAAAAAAAAAAAAAAAAAA/#{Base64.urlsafe_encode("https://img.example/a.png", padding: false)}"

  it "limits /img/ to 600 a minute per user, from any address" do
    SpecAccounts.create_user("admin@example.test", admin: true)
    browser = Browser.new.sign_in_as(SpecAccounts.create_user("user@example.test"))
    601.times do |i|
      browser.peer = "203.0.113.#{i % 3 + 1}"
      response = browser.get(image)
      throttled?(response).should eq(i == 600)
      response.status.should eq 404 unless i == 600
    end

    other = Browser.new.sign_in_as(SpecAccounts.create_user("other@example.test"))
    other.peer = "203.0.113.50"
    throttled?(other.get(image)).should be_false
  end

  it "limits /img/ to 600 a minute per address, for any user" do
    SpecAccounts.create_user("admin@example.test", admin: true)
    readers = (1..3).map { |n| Browser.new.sign_in_as(SpecAccounts.create_user("user#{n}@example.test")) }
    601.times { |i| throttled?(readers[i % 3].get(image)).should eq(i == 600) }
  end

  it "keeps the user's data when a request is refused" do
    SpecAccounts.create_user("admin@example.test", admin: true)
    user = SpecAccounts.create_user("user@example.test")
    browser = Browser.new.sign_in_as(user)
    5.times { browser.post("/settings/delete-account", {"password" => "wrong password!"}) }
    throttled?(browser.post("/settings/delete-account", {"password" => SpecAccounts::PASSWORD})).should be_true
    Accounts::User.filter(pk: user.pk).exists?.should be_true
  end
end
