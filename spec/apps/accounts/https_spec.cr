require "../../spec_helper"
require "log/spec"

TRUSTED_PROXY = "10.0.0.1"

# What production does at start-up (Hedgerow::Settings.configure_production!), on the live settings.
private def as_production(insecure = false, &)
  previous_proto = Marten.settings.use_x_forwarded_proto
  Marten.settings.use_x_forwarded_proto = true
  Hedgerow.settings.trusted_proxies = [TRUSTED_PROXY]
  Hedgerow.settings.insecure_http = insecure
  Hedgerow::Settings.configure_https!(Marten.settings, !insecure)
  yield
ensure
  Marten.settings.use_x_forwarded_proto = previous_proto == true
  Hedgerow.settings.trusted_proxies = [] of String
  Hedgerow.settings.insecure_http = false
  Hedgerow::Settings.configure_https!(Marten.settings, false)
end

private def via_proxy(browser : Browser) : Browser
  browser.peer = TRUSTED_PROXY
  browser
end

HTTPS = {"X-Forwarded-Proto" => "https", "X-Forwarded-For" => "203.0.113.5"}

describe "HTTPS by default (ADR-0024)" do
  it "switches on in production unless HEDGEROW_INSECURE_HTTP is set, and never in test" do
    env = {"HEDGEROW_SECRET_KEY" => "s", "HEDGEROW_ALLOWED_HOSTS" => "rss.example.test"}
    config = Marten::Conf::GlobalSettings.new
    config.middleware = [Hedgerow::SecurityHeaders, Marten::Middleware::Session] of Marten::Middleware.class
    Hedgerow::Settings.configure_production!(config, env)
    config.hedgerow.as(Hedgerow::Settings).enforce_https?.should be_true
    config.sessions.cookie_secure.should be_true
    config.csrf.cookie_secure.should be_true
    config.use_x_forwarded_proto.should be_true
    config.middleware.should eq [Hedgerow::SecurityHeaders, Marten::Middleware::AssetServing, Marten::Middleware::Session]

    insecure = Marten::Conf::GlobalSettings.new
    Hedgerow::Settings.configure_production!(insecure, env.merge({"HEDGEROW_INSECURE_HTTP" => "true"}))
    insecure.hedgerow.as(Hedgerow::Settings).enforce_https?.should be_false
    insecure.sessions.cookie_secure.should be_false
    insecure.csrf.cookie_secure.should be_false

    Hedgerow.settings.enforce_https?.should be_false
    Marten.settings.sessions.cookie_secure.should be_false
    Marten.settings.use_x_forwarded_proto.should be_false
  end

  it "answers plain HTTP with the 403 fix page, except /health" do
    as_production do
      response = Browser.new.get("/sign-in")
      response.status.should eq 403
      response.content.should contain("HEDGEROW_TRUSTED_PROXIES")
      response.content.should contain("HEDGEROW_INSECURE_HTTP=true")
      response.content.should_not contain("<link")
      response.headers["Strict-Transport-Security"]?.should be_nil
      response.headers["Content-Security-Policy"].should start_with("default-src 'self'")
      Browser.new.post("/sign-in", {"email" => "a@example.test", "password" => "x"}).status.should eq 403
      Browser.new.get("/sign-in", headers: {"Accept-Language" => "de"}).content.should contain("Diese Instanz antwortet nur über HTTPS")

      health = Browser.new.get("/health")
      health.status.should eq 200
      health.content.should eq "ok"
    end
  end

  it "trusts X-Forwarded-Proto from a trusted proxy: Secure cookies and HSTS" do
    SpecAccounts.create_user("user@example.test", admin: true)
    as_production do
      browser = via_proxy(Browser.new)
      page = browser.get("/sign-in", headers: HTTPS)
      page.status.should eq 200
      page.headers["Strict-Transport-Security"].should eq "max-age=31536000"
      browser.set_cookie("csrftoken").not_nil!.secure.should be_true

      response = browser.post("/sign-in", {"email" => "user@example.test", "password" => SpecAccounts::PASSWORD}, headers: HTTPS)
      response.status.should eq 302
      response.headers["Strict-Transport-Security"].should eq "max-age=31536000"
      browser.set_cookie("hedgerow_session").not_nil!.secure.should be_true
      browser.set_cookie("hedgerow_theme").not_nil!.secure.should be_true
      browser.get("/settings", headers: HTTPS).status.should eq 200
      missing = browser.get("/missing", headers: HTTPS)
      missing.status.should eq 404
      missing.headers["Strict-Transport-Security"].should eq "max-age=31536000"
      missing.headers["X-Content-Type-Options"].should eq "nosniff"
    end
  end

  it "ignores X-Forwarded-Proto from an untrusted peer" do
    as_production do
      response = Browser.new.get("/sign-in", headers: HTTPS)
      response.status.should eq 403
      response.headers["Strict-Transport-Security"]?.should be_nil
    end
  end

  it "drops Secure, HSTS and the 403 with HEDGEROW_INSECURE_HTTP=true and warns at start" do
    SpecAccounts.create_user("user@example.test", admin: true)
    as_production(insecure: true) do
      browser = Browser.new
      page = via_proxy(browser).get("/sign-in", headers: HTTPS)
      page.status.should eq 200
      page.headers["Strict-Transport-Security"]?.should be_nil
      browser.set_cookie("csrftoken").not_nil!.secure.should be_false
      browser.sign_in("user@example.test").status.should eq 302
      browser.set_cookie("hedgerow_session").not_nil!.secure.should be_false

      Log.capture do |logs|
        Hedgerow::Settings.log_insecure_http_warning(Hedgerow.settings, production: true)
        logs.check(:warn, /HEDGEROW_INSECURE_HTTP is set/)
      end
      Log.capture do |logs|
        Hedgerow::Settings.log_insecure_http_warning(Hedgerow.settings, production: false)
        logs.empty
      end
    end
  end
end
