require "../../spec_helper"

private alias FeedParser = Fetching::FeedParser

private def parse(fixture : String, url = "https://feeds.example/feed") : FeedParser::Feed
  FeedParser.parse(File.read("spec/fixtures/feeds/#{fixture}"), URI.parse(url))
end

private def by_guid(feed : FeedParser::Feed) : Hash(String, FeedParser::Entry)
  feed.entries.to_h { |entry| {entry.guid, entry} }
end

private EXPECTED = FeedParser::Feed.new(
  title: "Hedgerow Test Feed", site_url: "https://feeds.example/", language: "en",
  entries: [
    FeedParser::Entry.new(
      guid: "https://feeds.example/posts/2", url: "https://feeds.example/posts/2", title: "Second post",
      author: "Ada", content_html: %(<p>Second <b>post</b> body.</p><img src="https://feeds.example/images/2.png">),
      summary: "Second summary", published_at: Time.utc(2026, 11, 20, 10, 0, 0),
      image_url: "https://feeds.example/images/2.png", base_url: "https://feeds.example/posts/2"),
    FeedParser::Entry.new(
      guid: "https://feeds.example/posts/1", url: "https://feeds.example/posts/1", title: "First post",
      author: "Grace", content_html: %(<p>First body.</p><img src="https://feeds.example/images/1.png">),
      summary: "First summary", published_at: Time.utc(2026, 11, 19, 8, 30, 0),
      image_url: nil, base_url: "https://feeds.example/posts/1"),
  ])

describe Fetching::FeedParser do
  %w(rss2.xml rss1.rdf atom.xml jsonfeed10.json jsonfeed11.json).each do |fixture|
    it "reads #{fixture} into the common struct, language included" do
      parse(fixture).should eq EXPECTED
    end
  end

  it "reads Atom xhtml and text content" do
    feed = FeedParser.parse(<<-XML, URI.parse("https://atom.example/feed"))
      <feed xmlns="http://www.w3.org/2005/Atom"><title type="xhtml"><div xmlns="http://www.w3.org/1999/xhtml">A <b>bold</b> title</div></title>
      <entry><id>x</id><title>t</title><content type="xhtml"><div xmlns="http://www.w3.org/1999/xhtml"><p>Hi <em>there</em></p></div></content></entry>
      <entry><id>y</id><title>u</title><content type="text">1 &lt; 2 &amp; "quoted"</content></entry></feed>
      XML
    feed.title.should eq "A bold title"
    feed.entries[0].content_html.should eq "<p>Hi <em>there</em></p>"
    feed.entries[1].content_html.should eq "1 &lt; 2 &amp; &quot;quoted&quot;"
  end

  it "converts the ISO-8859-1 fixture once SafeHTTP has decoded it" do
    text = String.new(File.read("spec/fixtures/feeds/latin1.xml").to_slice, "ISO-8859-1")
    feed = FeedParser.parse(text, URI.parse("https://latin1.example/feed"))
    feed.title.should eq "Grüße aus Köln"
    feed.entries.first.title.should eq "Äpfel und Öl"
  end

  describe "guids (ADR-0006)" do
    it "falls back to the entry URL, then to a hash of title and date, and hashes long ones" do
      entries = parse("guids.xml").entries.to_h { |entry| {entry.title, entry.guid} }
      entries["Has guid"].should eq "abc-123"
      entries["Link only"].should eq "https://guids.example/b"
      # The entry URL as resolved, so a publisher writing `c` or `/c` keeps one entry.
      entries["Relative one"].should eq "https://guids.example/c"
      entries["Relative two"].should eq "https://guids.example/c"
      entries["Title and date only"].should eq "sha256:" + Digest::SHA256.hexdigest("Title and date only|2026-11-20T10:00:00Z")
      long = File.read("spec/fixtures/feeds/guids.xml")[/<guid>(https:\/\/guids\.example\/0+)<\/guid>/, 1]
      long.size.should be > 512
      entries["Long guid"].should eq "sha256:" + Digest::SHA256.hexdigest(long)
      entries.values.all? { |guid| guid.size <= 512 }.should be_true
    end
  end

  describe "relative URLs" do
    it "resolves against the entry URL, then the site URL, then the feed URL" do
      entries = parse("relative.xml", "https://relative.example/feeds/main.xml").entries.to_h { |e| {e.title, e} }

      relative = entries["Relative entry URL"]
      relative.url.should eq "https://relative.example/blog/posts/a"
      relative.base_url.should eq "https://relative.example/blog/" # a relative entry URL is no base
      relative.image_url.should eq "https://relative.example/blog/img/a.png"

      missing = entries["No entry URL"]
      missing.url.should be_nil
      missing.base_url.should eq "https://relative.example/blog/"
      missing.image_url.should eq "https://relative.example/blog/thumb/b.png"

      absolute = entries["Absolute entry URL"]
      absolute.base_url.should eq "https://other.example/c/"
      absolute.image_url.should eq "https://other.example/c/c.jpg"
    end

    it "resolves a relative site URL against the feed URL, and uses the feed URL when there is none" do
      parse("relative.xml", "https://relative.example/feeds/main.xml").site_url.should eq "https://relative.example/blog/"

      feed = parse("relative-no-site.xml", "https://relative.example/feeds/main.xml")
      feed.site_url.should be_nil
      entries = feed.entries.to_h { |e| {e.title, e} }
      entries["Relative entry URL"].url.should eq "https://relative.example/feeds/posts/x"
      entries["No entry URL"].base_url.should eq "https://relative.example/feeds/main.xml"
      entries["No entry URL"].image_url.should eq "https://relative.example/feeds/pic.png"
    end

    it "keeps only http and https URLs" do
      unsafe = parse("relative.xml", "https://relative.example/feeds/main.xml").entries.find!(&.title.==("Unsafe entry URL"))
      unsafe.url.should be_nil
      unsafe.image_url.should be_nil
      unsafe.guid.should eq "sha256:" + Digest::SHA256.hexdigest("Unsafe entry URL|") # no usable entry URL
    end
  end

  it "keeps only the 200 newest items, newest first, from a feed in no particular order" do
    # The undated entry counts as newest (Phase 1.3 dates it at first sight); equal dates keep the
    # feed's order; then the newest of the 250 dated items.
    parse("many.xml").entries.map(&.guid).should eq ["undated", "tie-a", "tie-b"] + (54..250).to_a.reverse.map { |i| "item-#{i}" }
  end

  it "reads a feed that starts with a byte order mark" do
    FeedParser.parse("\uFEFF" + File.read("spec/fixtures/feeds/rss2.xml"), URI.parse("https://feeds.example/feed")).should eq EXPECTED
  end

  it "reads RFC 822 dates with named and numeric zones, RFC 3339 and missing dates" do
    dates = by_guid(parse("dates.xml")).transform_values(&.published_at)
    ten = Time.utc(2026, 11, 20, 10, 0, 0)
    %w(gmt ut est edt pst numeric no-weekday no-seconds rfc3339).each { |guid| dates[guid].should eq(ten), guid }
    dates["fraction"].should eq ten + 123.milliseconds
    dates["missing"].should be_nil
    dates["garbage"].should be_nil
  end

  it "takes the image from media:thumbnail, media:content or an image enclosure, never from the content" do
    images = by_guid(parse("images.xml")).transform_values(&.image_url)
    images["thumbnail"].should eq "https://images.example/thumb.jpg"
    images["content"].should eq "https://images.example/content.jpg"
    images["group"].should eq "https://images.example/group.jpg"
    images["enclosure"].should eq "https://images.example/enclosure.jpg"
    # A multi-MB article image is no list thumbnail (ADR-0008, corrected 2026-11-30).
    images["first-img"].should be_nil
    images["uppercase"].should be_nil
    images["none"].should be_nil
  end

  describe "not a feed" do
    {"xxe.xml" => "an external entity", "billion-laughs.xml" => "a billion-laughs document",
     "page.html" => "an HTML page", "xhtml-page.html" => "well-formed XHTML"}.each do |fixture, what|
      it "refuses #{what} without expanding anything" do
        started = Time.instant
        expect_raises(FeedParser::NotAFeed) { parse(fixture) }
        (Time.instant - started).should be < 1.second
      end
    end

    it "refuses broken XML, other JSON and empty input" do
      ["<rss><channel><title>x</channel>", %({"title": "no version"}), %({"version": "https://example.test/"}),
       "{not json", "", "   ", "plain text", %(<?xml version="1.0"?><rss version="2.0"></rss>)].each do |text|
        expect_raises(FeedParser::NotAFeed) { FeedParser.parse(text, URI.parse("https://x.example/")) }
      end
    end
  end
end
