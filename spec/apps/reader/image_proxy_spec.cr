require "../../spec_helper"
require "../../support/fixture_server"

private def with_reader(&)
  server = HedgerowTest::FixtureServer.new.start
  Fetching::SafeHTTP.allow_loopback_for_specs!(server.port)
  SpecAccounts.create_user("admin@example.test", admin: true)
  yield server, Browser.new.sign_in_as(SpecAccounts.create_user("reader@example.test"))
ensure
  server.try &.close
end

private def proxied(url : String) : String
  Reader::ImageURL.sign(url)
end

describe Reader::ImageProxyHandler do
  it "sends a signed-in reader the image with the ADR-0011 headers" do
    with_reader do |server, browser|
      response = browser.get(proxied(server.url("/images/pixel.png")))
      response.status.should eq 200
      response.content.to_slice.should eq File.read("spec/fixtures/images/pixel.png").to_slice
      response.content_type.should eq "image/png"
      response.headers["Cache-Control"].should eq "private, max-age=604800, immutable"
      response.headers["X-Content-Type-Options"].should eq "nosniff"
      response.headers["Content-Security-Policy"].should eq "default-src 'none'; style-src 'unsafe-inline'; sandbox"
    end
  end

  it "sends an SVG under the sandbox policy, not the page policy" do
    with_reader do |server, browser|
      response = browser.get(proxied(server.url("/images/leaf.svg")))
      response.status.should eq 200
      response.content_type.should eq "image/svg+xml"
      response.headers["Content-Security-Policy"].should eq "default-src 'none'; style-src 'unsafe-inline'; sandbox"
    end
  end

  it "answers 404 to a bad signature, a signed-out visitor, a non-image, a missing image, an SSRF target and a bad port" do
    with_reader do |server, browser|
      image = server.url("/images/pixel.png")
      _, _, sig, _ = proxied(server.url("/images/leaf.svg")).split('/')
      _, _, _, b64 = proxied(image).split('/')

      browser.get("/img/#{sig}/#{b64}").status.should eq 404
      Browser.new.get(proxied(image)).status.should eq 404 # not a redirect to sign-in
      browser.get(proxied(image + "?content_type=text/html")).status.should eq 404
      browser.get(proxied(server.url("/images/missing.png"))).status.should eq 404
      browser.get(proxied("http://169.254.169.254/latest/meta-data/")).status.should eq 404
      browser.get(proxied("http://127.0.0.1:1/x.png")).status.should eq 404
      browser.get(proxied("http://127.0.0.1:65536/x.png")).status.should eq 404
      browser.get(proxied("http://img.example:99999999999999999999/x.png")).status.should eq 404
      browser.get(proxied(server.url("/redirect/302?to=http://127.0.0.1:65536/x.png"))).status.should eq 404
      server.request_count("/images/pixel.png").should eq 1 # only the non-image request went out
    end
  end
end
