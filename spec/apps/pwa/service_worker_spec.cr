require "../../spec_helper"
require "digest/sha256"

describe Pwa::ServiceWorkerHandler do
  it "is served from the root as JavaScript with Cache-Control: no-cache, signed out too" do
    response = Browser.new.get("/sw.js")
    response.status.should eq 200
    response.content_type.should start_with "text/javascript"
    response.headers["Cache-Control"].should eq "no-cache"
    response.content.should contain %("offline":"/offline")
    response.content.should_not contain "workbox"
  end

  it "names its caches with the build and the asset manifest's hash" do
    manifest = File.tempfile("manifest", ".json") { |file| file.print %({"css/tokens.css":"css/tokens.0123456789ab.css"}) }
    previous = Marten.assets.manifests
    begin
      Marten.assets.manifests = [manifest.path]
      hash = Digest::SHA256.hexdigest(File.read(manifest.path))[0, 16]
      Pwa.asset_hash.should eq hash
      version = Digest::SHA256.hexdigest("#{Pwa::BUILD}\n#{hash}")[0, 16]
      script = Browser.new.get("/sw.js").content
      script.should contain %("version":"#{version}")
      script.should contain "const STATIC = `hedgerow-${CONFIG.version}-static`"

      File.write(manifest.path, %({"css/tokens.css":"css/tokens.ba9876543210.css"}))
      Browser.new.get("/sw.js").content.should_not contain version
    ensure
      Marten.assets.manifests = previous
      manifest.delete
    end
  end

  it "changes its cache version with the build alone, so a template-only deploy invalidates too" do
    Pwa::BUILD.should match /\A\d{8}T\d{6}Z\z/
    Pwa.cache_version("20261202T120000Z").should_not eq Pwa.cache_version("20261202T120001Z")
    Pwa.cache_version.should match /\A[0-9a-f]{16}\z/
  end

  it "has a hash of the asset files without a manifest" do
    Marten.assets.manifests.should be_empty
    Pwa.asset_hash.should match /\A[0-9a-f]{16}\z/
  end
end

describe Pwa::OfflineHandler do
  it "renders the offline page signed out, in German too" do
    response = Browser.new.get("/offline")
    response.status.should eq 200
    response.content.should contain "You are offline"
    Browser.new.get("/offline", headers: {"Accept-Language" => "de"}).content.should contain "Du bist offline"
  end
end
