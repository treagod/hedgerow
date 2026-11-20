require "../spec_helper"

private def csp(nonce : String, assets = "") : String
  "default-src 'self'; script-src 'self'#{assets} 'nonce-#{nonce}'; style-src 'self'#{assets} 'nonce-#{nonce}'; " \
  "img-src 'self'#{assets} data:; font-src 'self'#{assets}; connect-src 'self'; manifest-src 'self'; " \
  "worker-src 'self'; frame-src 'none'; frame-ancestors 'none'; object-src 'none'; base-uri 'none'; " \
  "form-action 'self'"
end

describe Hedgerow::SecurityHeaders do
  it "sends the ADR-0017 policy with the nonce of the importmap script and the csp-nonce meta" do
    response = Browser.new.get("/sign-in")
    html = response.content
    nonce = html.match!(/<meta name="csp-nonce" content="([^"]+)">/)[1]
    html.should contain(%(<script type="importmap" nonce="#{nonce}">))
    response.headers["Content-Security-Policy"].should eq csp(nonce)
    other = Browser.new.get("/sign-in").content.match!(/<meta name="csp-nonce" content="([^"]+)">/)[1]
    other.should_not eq nonce
  end

  it "sends the other headers on pages, redirects and /health" do
    browser = Browser.new
    [browser.get("/sign-in"), browser.get("/settings"), browser.get("/health")].each do |response|
      headers = response.headers
      headers["Content-Security-Policy"].should start_with("default-src 'self'; ")
      headers["X-Content-Type-Options"].should eq "nosniff"
      headers["Referrer-Policy"].should eq "same-origin"
      headers["X-Frame-Options"].should eq "DENY"
      headers["Cross-Origin-Opener-Policy"].should eq "same-origin"
      headers["Permissions-Policy"].should eq "camera=(), microphone=(), geolocation=()"
      headers["Strict-Transport-Security"]?.should be_nil # plain HTTP in test (ADR-0024)
    end
  end

  it "adds the ASSETS_URL origin to script-src, style-src, font-src and img-src" do
    previous = Marten.settings.assets.url
    Marten.settings.assets.url = "https://cdn.example.test:8443/hedgerow/"
    Hedgerow::SecurityHeaders.policy("abc").should eq csp("abc", " https://cdn.example.test:8443")
    Marten.settings.assets.url = "https://cdn.example.test/assets/"
    Hedgerow::SecurityHeaders.policy("abc").should eq csp("abc", " https://cdn.example.test")
  ensure
    Marten.settings.assets.url = previous.not_nil!
  end
end
