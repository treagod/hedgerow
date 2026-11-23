require "../../spec_helper"

private alias ImageURL = Reader::ImageURL

# The original URL behind a signed `/img/` path, or nil.
private def original(path : String) : String?
  _, prefix, sig, b64 = path.split('/')
  prefix.should eq "img"
  ImageURL.verify(sig, b64)
end

private def sources(html : String) : Array(String)
  html.scan(/<img[^>]* src="([^"]+)"/).map(&.[1])
end

private STORED = Fetching::Sanitizer.clean(
  %(<p>A <img src="https://img.example/a.png?w=1&amp;h=2" alt="A"> and <img src="b.png" alt="B"></p>), "https://blog.example/post/")

describe Reader::ImageURL do
  it "signs a URL as /img/<16-byte signature>/<base64url of the URL>" do
    path = ImageURL.sign("https://img.example/a.png?w=1&h=2")
    path.should match(%r{\A/img/[A-Za-z0-9_-]{22}/[A-Za-z0-9_-]+\z})
    original(path).should eq "https://img.example/a.png?w=1&h=2"
  end

  it "refuses a wrong signature, another URL, broken base64 and other schemes" do
    _, _, sig, b64 = ImageURL.sign("https://img.example/a.png").split('/')
    _, _, other_sig, other_b64 = ImageURL.sign("https://img.example/b.png").split('/')
    ImageURL.verify(other_sig, b64).should be_nil
    ImageURL.verify(sig, other_b64).should be_nil
    ImageURL.verify(sig.sub(/\A./) { |c| c == "A" ? "B" : "A" }, b64).should be_nil
    ImageURL.verify(sig, "%%%").should be_nil
    ImageURL.verify("", "").should be_nil
    %w(javascript:alert(1) file:///etc/passwd data:image/png,x).each do |url|
      original(ImageURL.sign(url)).should be_nil
    end
  end

  it "points every img src at the proxy when a page renders, and stored HTML has none" do
    STORED.should_not contain("/img/")
    html = ImageURL.rewrite(STORED)
    sources(html).map { |src| original(src) }.should eq ["https://img.example/a.png?w=1&h=2", "https://blog.example/post/b.png"]
    html.should contain(%(alt="A"))
    html.should contain(%(loading="lazy"))
  end

  it "gives working URLs for the same stored HTML after the secret key changes" do
    key = Marten.settings.secret_key
    before = sources(ImageURL.rewrite(STORED))
    Marten.settings.secret_key = "a different secret key, only for this example"
    after = sources(ImageURL.rewrite(STORED))

    after.should_not eq before
    after.map { |src| original(src) }.should eq ["https://img.example/a.png?w=1&h=2", "https://blog.example/post/b.png"]
    before.map { |src| original(src) }.should eq [nil, nil]
  ensure
    key.try { |value| Marten.settings.secret_key = value }
  end
end
