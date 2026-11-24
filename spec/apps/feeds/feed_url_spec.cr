require "../../spec_helper"

private def key(url : String) : String?
  Feeds::FeedURL.normalize(url).try { |normalized| Feeds::FeedURL.key(normalized) }
end

describe Feeds::FeedURL do
  it "gives two spellings of one feed one url_key (ADR-0027)" do
    Feeds::FeedURL.normalize("HTTP://Example.COM:80/feed/#x").should eq "http://example.com/feed/"
    key("HTTP://Example.COM:80/feed/#x").should eq "example.com/feed"
    key("https://example.com/feed").should eq "example.com/feed"
    key("https://example.com:443").should eq "example.com"
    key("https://example.com:8443/feed").should eq "example.com:8443/feed"
  end

  it "turns an IDN host into punycode and keeps the case of path and query" do
    Feeds::FeedURL.normalize("https://Bücher.Example/Feed/Atom.XML?Tag=Neu&a=1")
      .should eq "https://xn--bcher-kva.example/Feed/Atom.XML?Tag=Neu&a=1"
  end

  it "percent-encodes bytes outside printable ASCII and leaves encoded ones alone" do
    Feeds::FeedURL.normalize("https://example.com/ä?q=ü").should eq "https://example.com/%C3%A4?q=%C3%BC"
    Feeds::FeedURL.normalize("https://example.com/%C3%A4").should eq "https://example.com/%C3%A4"
  end

  it "takes ports up to 65535 and refuses larger ones" do
    Feeds::FeedURL.normalize("https://example.com:65535/feed").should eq "https://example.com:65535/feed"
    Feeds::FeedURL.normalize("https://example.com:70000/feed").should be_nil
    Feeds::FeedURL.normalize("https://example.com:2147483648/feed").should be_nil
  end

  it "refuses what is not an http(s) URL with a host" do
    ["ftp://example.com/feed", "javascript:alert(1)", "https://user:pass@example.com/", "https:///feed",
     "https://example.com/\nfeed", "/feed", "https://example.com/#{"a" * 2048}"].each do |url|
      Feeds::FeedURL.normalize(url).should be_nil, url
    end
  end
end
