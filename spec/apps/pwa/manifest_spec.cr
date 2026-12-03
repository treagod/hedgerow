require "../../spec_helper"
require "json"

# Width and height from a PNG's IHDR chunk.
private def png_size(path : String) : String
  bytes = File.open(path, &.getb_to_end)
  bytes[0, 8].should eq Bytes[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
  width = IO::ByteFormat::BigEndian.decode(UInt32, bytes[16, 4])
  height = IO::ByteFormat::BigEndian.decode(UInt32, bytes[20, 4])
  "#{width}x#{height}"
end

private def asset_file(url : String) : String
  "src/assets/#{url.lchop(Marten.settings.assets.url)}"
end

describe Pwa::ManifestHandler do
  it "has the fields of ADR-0021, signed out too" do
    response = Browser.new.get("/manifest.webmanifest")
    response.status.should eq 200
    response.content_type.should start_with "application/manifest+json"
    response.headers["Cache-Control"].should eq "private, no-store"
    manifest = JSON.parse(response.content)
    manifest["name"].should eq "Hedgerow"
    manifest["start_url"].should eq "/unread"
    manifest["scope"].should eq "/"
    manifest["display"].should eq "standalone"
    manifest["theme_color"].should eq "#F7F6F1"
    manifest["background_color"].should eq "#F7F6F1"
  end

  it "takes its colours from the canvas of the user's theme or the theme cookie" do
    user = SpecAccounts.create_user("dark@example.test")
    user.update!(theme: "dark")
    manifest = JSON.parse(Browser.new.sign_in_as(user).get("/manifest.webmanifest").content)
    manifest["theme_color"].should eq "#101B16"
    manifest["background_color"].should eq "#101B16"

    browser = Browser.new
    browser.jar[Accounts::THEME_COOKIE] = "dark"
    JSON.parse(browser.get("/manifest.webmanifest").content)["background_color"].should eq "#101B16"
  end

  it "lists 192 and 512 px icons and their maskable variants, and the files have those sizes" do
    icons = JSON.parse(Browser.new.get("/manifest.webmanifest").content)["icons"].as_a
    icons.map { |icon| {icon["sizes"].as_s, icon["purpose"]?.try(&.as_s) || "any"} }.sort.should eq [
      {"192x192", "any"}, {"192x192", "maskable"}, {"512x512", "any"}, {"512x512", "maskable"},
    ]
    icons.each do |icon|
      icon["type"].should eq "image/png"
      png_size(asset_file(icon["src"].as_s)).should eq icon["sizes"].as_s
    end
  end

  it "is linked from every page, with the 180 px apple-touch-icon" do
    html = Browser.new.get("/sign-in").content
    html.should contain %(<link rel="manifest" href="/manifest.webmanifest" crossorigin="use-credentials">)
    href = html.match!(/<link rel="apple-touch-icon" href="([^"]+)">/)[1]
    png_size(asset_file(href)).should eq "180x180"
  end
end
