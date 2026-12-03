require "../../spec_helper"

private alias Readability = Extraction::Readability
private alias Sanitizer = Fetching::Sanitizer

private URL      = "https://example.test/news/2026/11/story.html"
private FIXTURES = "spec/fixtures/extraction"
# PLAN Phase 2.1: one case each, plus `no-article`.
private CASES = %w(plain-blog news utility-css link-heavy-code latin1 br-paragraphs base-href)

# The page as the pipeline gets it: bytes decoded by SafeHTTP. The server sends no charset, so the
# latin1 page is read through its <meta charset>.
private def page(name : String) : String
  body = File.open("#{FIXTURES}/#{name}/page.html", &.getb_to_end)
  Fetching::SafeHTTP::Result.new(200, HTTP::Headers{"Content-Type" => "text/html"}, body, URI.parse(URL),
    [] of Fetching::SafeHTTP::Redirect).text
end

private def lines(name : String, file : String) : Array(String)
  File.read_lines("#{FIXTURES}/#{name}/#{file}").map(&.strip).reject(&.empty?)
end

# What the reader would store: the extraction, sanitized. Sanitizing must keep it whole: no text,
# link, image, code block, table or heading lost, and a second pass changes nothing.
private def stored(name : String) : String
  article = Readability.extract(page(name), URL) || fail "#{name}: no article extracted"
  html = Sanitizer.clean(article.html, URL)
  Sanitizer.text(html).should eq Sanitizer.text(article.html)
  structure(html).should eq structure(article.html)
  Sanitizer.clean(html, URL).should eq html
  html
end

# Links and images with their URLs, code blocks, tables and headings, in order; the sanitizer turns
# <h1> into <h2>.
private def structure(html : String) : Array(String)
  _, body = Sanitizer.fragment(html)
  body.css("a[href], img[src], pre, table, h1, h2, h3, h4, h5, h6").map do |n|
    "#{n.tag_name == "h1" ? "h2" : n.tag_name} #{n["href"]? || n["src"]?}"
  end.to_a
end

private def stored_html(html : String) : String
  article = Readability.extract(html, URL) || fail "no article extracted"
  Sanitizer.clean(article.html, URL)
end

# The text of each <p> in *html*.
private def paragraphs(html : String) : Array(String)
  _, body = Sanitizer.fragment(html)
  body.css("p").map { |p| Sanitizer.text(p.inner_html) }.to_a
end

private def count(html : String, tag : String) : Int32
  html.scan(/<#{tag}[\s>]/).size
end

private SENTENCE = "Hedges are planted in winter, cut back in late winter, and laid every few years."

# Work units, measured: the large page needs 3,978,109, the fixtures at most 18,069. A change that
# makes extraction re-scan the tree fails these limits on any machine.
private LARGE_PAGE_WORK = 5_000_000
private FIXTURE_WORK    =    30_000

# The spec build is not a release build; a page that really hangs takes minutes or forever.
private def finishes_quickly(&)
  started = Time.instant
  result = yield
  (Time.instant - started).should be < 10.seconds
  result
end

# About as large as the spike's largest page (1.1 MB): a 500-link nav, 300 paragraphs and 50
# highlighted code blocks, about 40,000 elements.
private def large_page : String
  String.build do |io|
    io << "<html><head><title>A long field guide</title></head><body><nav>"
    500.times { |i| io << %(<a href="/tags/#{i}">Tag #{i}</a> ) }
    io << "</nav><article><h1>A long field guide</h1>"
    300.times do |i|
      io << "<p>Paragraph #{i}: #{SENTENCE} #{SENTENCE}</p>"
      next unless i % 6 == 0
      io << %(<pre><code class="language-crystal">)
      150.times do |line|
        io << %(<span class="k">def</span> <span class="nf">step_#{line}</span><span class="p">(</span>) \
              %(<span class="n">x</span><span class="p">)</span> = x + #{line}\n)
      end
      io << "</code></pre>"
    end
    io << "</article><footer><p>Field guide footer.</p></footer></body></html>"
  end
end

describe Extraction::Readability do
  it "has every case PLAN.md lists" do
    CASES.each do |name|
      %w(page.html expected.txt absent.txt).each do |file|
        File.exists?("#{FIXTURES}/#{name}/#{file}").should be_true, "missing #{name}/#{file}"
      end
    end
    File.exists?("#{FIXTURES}/no-article/page.html").should be_true
  end

  CASES.each do |name|
    it "extracts #{name}" do
      text = Sanitizer.text(stored(name))
      lines(name, "expected.txt").each { |line| text.should contain(line), "#{name}: missing #{line.inspect}" }
      lines(name, "absent.txt").each { |line| text.should_not contain(line), "#{name}: kept #{line.inspect}" }
    end
  end

  # Owner-reported after Phase 3.1: a heading's permalink (an icon, a hidden "#", a blank link) shows
  # nothing, its URL least of all; the text, footnote and other links stay. Not in CASES: `stored`
  # wants every link kept.
  it "drops heading permalinks without showing their URL (heading-permalinks)" do
    article = Readability.extract(page("heading-permalinks"), URL) || fail "no article extracted"
    html = Sanitizer.clean(article.html, URL)
    text = Sanitizer.text(html)
    lines("heading-permalinks", "expected.txt").each { |line| text.should contain(line) }
    lines("heading-permalinks", "absent.txt").each { |line| text.should_not contain(line) }
    _, body = Sanitizer.fragment(html)
    body.css("h3").map { |heading| heading.inner_html.strip }.to_a.should eq ["The first cut", "Laying a hedge", "Tools"]
    body.css("a").map(&.["href"]).to_a.should eq ["https://example.test/guides/nesting-season/", "#{URL}#fn-1", "#{URL}#fnref-1"]
    Sanitizer.clean(html, URL).should eq html
  end

  it "keeps code blocks whose wrappers carry utility classes (deviation 1)" do
    count(stored("utility-css"), "pre").should eq 3
  end

  it "keeps code and a data table inside a link-heavy block (deviation 2)" do
    html = stored("link-heavy-code")
    count(html, "pre").should eq 1
    count(html, "table").should eq 1
  end

  it "turns <br><br> chains into paragraphs" do
    _, body = Sanitizer.fragment(stored("br-paragraphs"))
    paragraphs = body.css("p").map { |p| Sanitizer.text(p.inner_html) }.to_a
    places = lines("br-paragraphs", "expected.txt").map do |line|
      paragraphs.index(&.includes?(line)) || fail "#{line.inspect} is not inside a <p>"
    end
    places.uniq.size.should eq places.size
  end

  it "resolves relative URLs against <base href>" do
    html = stored("base-href")
    html.should contain %(src="https://example.test/archive/2026/images/chart.png")
    html.should contain %(href="https://example.test/archive/2026/notes.html")
    html.should contain %(href="https://example.test/about")
  end

  it "ignores a <base href> that is not http or https" do
    paragraph = "<p>Swifts nest under the eaves of old houses, and they return to the same hole every year.</p>"
    html = %(<html><head><base href="javascript:alert(1)//"></head><body><article>#{paragraph * 4}) +
           %(<p>The <a href="notes.html">field notes</a> list every nest we found this summer.</p></article></body></html>)
    article = Readability.extract(html, URL).not_nil!
    article.html.should contain %(href="https://example.test/news/2026/11/notes.html")
    article.html.should_not contain "javascript"
  end

  it "finds no article on a page with under 200 characters of text" do
    Readability.extract(page("no-article"), URL).should be_nil
  end

  it "reads a page whose bytes are not valid UTF-8" do
    raw = File.read("#{FIXTURES}/latin1/page.html") # ISO-8859-1 bytes, not decoded
    raw.valid_encoding?.should be_false
    article = Readability.extract(raw, URL) || fail "no article"
    article.html.valid_encoding?.should be_true
  end

  it "ignores a <base href> with a port beyond Int32 or without a host" do
    tail = %(<body><article>#{"<p>#{SENTENCE}</p>" * 4}<p><a href="notes.html">Notes</a> for the curious reader.</p></article></body>)
    {"http://example.test:99999999999/", "http:archive/"}.each do |base|
      article = Readability.extract(%(<html><head><base href="#{base}"></head>#{tail}</html>), URL) || fail "no article"
      article.html.should contain %(href="https://example.test/news/2026/11/notes.html")
    end
  end

  it "extracts paragraphs that sit directly in <body>" do
    html = "<html><body>#{"<p>#{SENTENCE}</p>" * 8}</body></html>"
    article = finishes_quickly { Readability.extract(html, URL) } || fail "no article"
    article.html.should contain SENTENCE
  end

  describe "like Readability.js" do
    it "turns <div> paragraphs into <p>, and keeps a lead with a link" do
      html = %(<html><body><div id="story"><div class="lead">The swifts are back, and <a href="/swifts">our survey</a> ) +
             %(counts them street by street this summer.</div>#{"<div>#{SENTENCE} #{SENTENCE}</div>" * 6}</div></body></html>)
      stored = stored_html(html)
      stored.should contain "The swifts are back"
      paragraphs(stored).size.should eq 7
    end

    it "keeps a page that sits in a <form>, as ASP.NET pages do" do
      body = "<h1>Swift season</h1>#{"<p>#{SENTENCE}</p>" * 8}"
      [%(<form id="aspnetForm" method="post"><input type="hidden" name="__VIEWSTATE" value="x"><div id="content">#{body}</div></form>),
       "<form>#{body}</form>"].each do |page|
        Sanitizer.text(stored_html("<html><body>#{page}</body></html>")).should contain SENTENCE
      end
    end

    it "removes only the first heading that repeats the title" do
      html = %(<html><head><title>Introduction to macros</title></head><body><article><h1>Introduction to macros</h1>) +
             %(<h2>Introduction</h2>#{"<p>#{SENTENCE}</p>" * 8}</article></body></html>)
      stored = stored_html(html)
      stored.should_not contain "Introduction to macros"
      stored.should contain ">Introduction</h2>"
    end

    it "scores a paragraph from 2 points, as split().length counts" do
      side = ["Swifts spend almost their whole lives in the air and they even sleep on the wing high above the old town on warm nights.",
              "Each pair comes back to the same hole under the same roof every May and the young leave the nest in early August."]
      side.each { |line| line.size.should be >= 100 }
      html = %(<html><body><div id="wrap"><div id="main">#{"<p>#{SENTENCE}</p>" * 5}</div>) +
             %(<div id="side"><p>#{side[0]}</p><p>#{side[1]}</p></div></div></body></html>)
      Sanitizer.text(stored_html(html)).should contain side[0] # 5 + 2 × 3 reaches the sibling threshold of 10
    end

    it "uses <noscript> images and images that only have a srcset" do
      html = %(<html><body><article>#{"<p>#{SENTENCE}</p>" * 6}) +
             %(<figure><img class="lazy" data-srcset="images/swift-300.jpg 300w, images/swift-1200.jpg 1200w"></figure>) +
             %(<p><img src="data:image/gif;base64,R0lGODlhAQABAAAAACw="><noscript><img src="images/nest.jpg" alt="A nest"></noscript></p>) +
             "</article></body></html>"
      stored = stored_html(html)
      stored.should contain %(src="https://example.test/news/2026/11/images/swift-1200.jpg")
      stored.should contain %(src="https://example.test/news/2026/11/images/nest.jpg")
    end

    it "does not wrap a link that holds a block in a <p>" do
      html = %(<html><body><div id="story">#{"<p>#{SENTENCE}</p>" * 6}) +
             %(<a href="/next" class="card"><div>Next: where the swifts go in winter</div></a></div></body></html>)
      article = Readability.extract(html, URL) || fail "no article"
      article.html.should_not contain %(<p><a href="https://example.test/next")
    end

    it "strips an unlikely block more than three levels below a layout table" do
      html = %(<html><body><table><tr><td><div id="story">#{"<p>#{SENTENCE}</p>" * 7}<div><div><section class="sidebar">) +
             %(<p>Most read this week: the swift census and the nest map</p></section></div></div></div></td></tr></table></body></html>)
      Sanitizer.text(stored_html(html)).should_not contain "Most read this week"
    end

    it "counts a link to # alone as a whole link" do
      html = %(<html><body><article>#{"<p>#{SENTENCE}</p>" * 7}<div><p>Share this story with a friend who likes birds. ) +
             %(<a href="#">Copy the link</a> or <a href="#">send it</a>.</p><p>Thanks for reading.</p></div></article></body></html>)
      Sanitizer.text(stored_html(html)).should_not contain "Thanks for reading"
    end

    it "spares the article's own block from the share cleanup" do
      html = %(<html><body><div class="post share-on">#{"<p>#{SENTENCE}</p>" * 3}</div></body></html>)
      Readability.extract(html, URL).should_not be_nil
    end

    it "does not score <html>" do
      html = %(<html class="article-page"><body><div>#{"<p>#{SENTENCE}</p>" * 4}</div>) +
             %(<div class="newsletter-box"><p>Get the weekly bird letter in your inbox every Sunday</p></div></body></html>)
      Sanitizer.text(stored_html(html)).should_not contain "Get the weekly bird letter"
    end

    it "removes scripts before reading <br> chains, and reads <font> as <span>" do
      lines = ["First line about the swifts that nest under the eaves of the old school.",
               "Second line about the swifts that circle the church tower every evening.",
               "Third line about the nests that we counted along the river this year."]
      html = %(<html><body><div id="content">#{lines[0]}<br><script>track()</script><br>#{lines[1]}<br><br>) +
             %(<font color="green">Third line about the nests</font> that we counted along the river this year.</div></body></html>)
      found = paragraphs(stored_html(html))
      places = lines.map { |line| found.index(&.includes?(line)) || fail "#{line.inspect} is not inside a <p>" }
      places.uniq.size.should eq 3
    end

    it "unwraps a table of one cell" do
      html = "<html><body><table><tr><td>#{"<p>#{SENTENCE}</p>" * 6}</td></tr></table></body></html>"
      count(stored_html(html), "table").should eq 0
    end

    it "removes empty blocks before it looks for the article's parent" do
      note = "Notes: the survey ran from May to August and counted every nest we could see from the street."
      html = %(<html><body><div id="outer"><div id="story">#{"<p>#{SENTENCE}</p>" * 5}</div><div class="ad-slot"></div></div>) +
             %(<p>#{note}</p></body></html>)
      Sanitizer.text(stored_html(html)).should contain note
    end

    it "keeps a table that colspan makes wide enough to be data" do
      rows = (1..3).join { |i| %(<tr><td colspan="5"><a href="/nests/#{i}">Swift nest #{i} by the old church</a></td></tr>) }
      html = "<html><body><article>#{"<p>#{SENTENCE}</p>" * 7}<table>#{rows}</table></article></body></html>"
      count(stored_html(html), "table").should eq 1
    end
  end

  describe "within its work limit" do
    it "keeps what an earlier attempt found when a later one runs out" do
      # 200 to 499 characters, so it tries again; parsing the comment again costs more than the limit.
      html = "<html><body><article>#{"<p>#{SENTENCE}</p>" * 3}</article><!-- #{"x" * 60_000} --></body></html>"
      Readability.extract(html, URL, work_limit: 50_000).should_not be_nil
    end

    it "checks each table once, however many blocks it holds" do
      cells = "<div><p>Row</p><p>x</p></div>" * 2_000
      html = %(<html><body><div id="story">#{"<p>#{SENTENCE}</p>" * 20}<table><tr><td>#{cells}</td><td>side</td></tr></table></div></body></html>)
      Readability.extract(html, URL).should_not be_nil
    end

    it "needs no more work than measured for the large page and the fixtures" do
      Readability.extract(large_page, URL, work_limit: LARGE_PAGE_WORK).should_not be_nil
      CASES.each { |name| Readability.extract(page(name), URL, work_limit: FIXTURE_WORK).should_not(be_nil, name) }
    end

    it "lets other fibers run during a long extraction" do
      ran = false
      spawn { ran = true }
      Readability.extract(large_page, URL)
      ran.should be_true
    end
  end

  describe "on hostile input" do
    it "refuses a page over 5 MB" do
      Readability.extract("<p>#{"a" * Fetching::SafeHTTP::FEED_BYTES}</p>", URL).should be_nil
    end

    it "stops on 100,000 nested <div>" do
      html = "<html><body>" + "<div>" * 100_000 + "<p>#{SENTENCE * 5}</p>" + "</div>" * 100_000 + "</body></html>"
      finishes_quickly { Readability.extract(html, URL) }.should be_nil
    end

    it "extracts from <section> nested 250 deep, each with a sentence" do
      html = "<html><body>" + "<section><p>#{SENTENCE}</p>" * 250 + "</section>" * 250 + "</body></html>"
      finishes_quickly { Readability.extract(html, URL) }.should_not be_nil
    end

    it "stops on a <select> with more than 2,000 options" do
      html = "<html><body><select>" + "<option>x" * 600_000 + "</select><p>#{SENTENCE * 5}</p></body></html>"
      finishes_quickly { Readability.extract(html, URL) }.should be_nil
    end

    it "finishes on a 1 MB lazy-image attribute that looks like a srcset" do
      html = %(<html><body><article><img data-src="x#{".jpg" * 250_000}">#{"<p>#{SENTENCE}</p>" * 10}</article></body></html>)
      finishes_quickly { Readability.extract(html, URL) }.should_not be_nil
    end

    it "does not parse <noscript> text again" do
      html = "<html><body><noscript>&lt;select&gt;" + "&lt;option&gt;" * 150_000 + "</noscript>" \
             "<article>#{"<p>#{SENTENCE}</p>" * 8}</article></body></html>"
      finishes_quickly { Readability.extract(html, URL) }.should_not be_nil
    end

    it "stops on a tag with 100,000 attributes" do
      html = "<html><body><div " + (1..100_000).join(' ') { |i| "a#{i.to_s(36)}" } + ">#{"<p>#{SENTENCE}</p>" * 8}</div></body></html>"
      finishes_quickly { Readability.extract(html, URL) }.should be_nil
    end

    it "stops on 1.7 million elements under 5 MB" do
      html = "<html><body>" + "<a>" * 1_700_000 + "</body></html>"
      html.bytesize.should be <= Fetching::SafeHTTP::FEED_BYTES
      finishes_quickly { Readability.extract(html, URL) }.should be_nil
    end

    it "extracts a large ordinary page within the work limit" do
      html = large_page
      html.bytesize.should be > 1_000_000
      article = finishes_quickly { Readability.extract(html, URL) } || fail "no article"
      article.html.should contain "Paragraph 0:"
      article.html.should contain "Paragraph 299:"
      count(article.html, "pre").should eq 50
    end
  end
end
