require "../../spec_helper"

private alias Sanitizer = Fetching::Sanitizer

private BASE = "https://example.test/post/"

# ADR-0010, written out again so the spec does not trust the implementation's own lists.
private ELEMENTS = %w(p br hr h2 h3 h4 h5 h6 blockquote pre code em strong b i u s del ins sub sup mark small abbr
  cite q kbd samp var time ul ol li dl dt dd figure figcaption img a table thead tbody tfoot tr th td caption
  details summary span div).to_set
private ATTRIBUTES = {
  "a" => %w(href rel target), "img" => %w(src alt width height loading decoding), "abbr" => %w(title),
  "time" => %w(datetime), "ol" => %w(start), "th" => %w(colspan rowspan), "td" => %w(colspan rowspan),
  "code" => %w(class), "pre" => %w(class),
}
private FORBIDDEN_TAG = /<\s*\/?\s*(script|style|iframe|object|embed|form|svg|math|template|noscript|base|meta|link|
  textarea|title|xmp|noembed|noframes|plaintext|frameset|frame|input|button|select|option|video|audio|source|param|
  area|map|picture|isindex|h1)\b/ix

private def parse_fragment(html : String) : Lexbor::Node
  body = Lexbor.new("").body!
  body.inner_html = html
  body
end

# What a browser builds from the stored HTML holds nothing outside the allowlist.
private def assert_safe(html : String, source : String) : Nil
  html.should_not match(FORBIDDEN_TAG), "#{source}: forbidden tag in #{html.inspect}"
  parse_fragment(html).scope.each do |node|
    next if node.is_text?

    tag = node.tag_name
    fail "#{source}: <#{tag}> in #{html.inspect}" unless ELEMENTS.includes?(tag)
    node.attributes.each do |name, value|
      fail "#{source}: #{tag}[#{name}] in #{html.inspect}" unless ATTRIBUTES.fetch(tag, [] of String).includes?(name)
      case {tag, name}
      when {"a", "href"}
        value.should match(/\A(https?:\/\/|mailto:)/i), "#{source}: href #{value.inspect}"
      when {"img", "src"}
        value.should match(/\Ahttps?:\/\//i), "#{source}: src #{value.inspect}"
      when {_, "class"}
        value.should match(/\A(language-[a-z0-9+#-]+ ?)+\z/), "#{source}: class #{value.inspect}"
      end
    end
  end
end

private def clean(html : String) : String
  Sanitizer.clean(html, BASE)
end

describe Fetching::Sanitizer do
  describe "the XSS corpus" do
    files = Dir.glob("spec/fixtures/xss/*.html").sort

    it "is checked by a safety check that catches unsafe output" do
      ["<script>x</script>", %(<img src="https://a.example/b" onerror="x">), %(<a href="javascript:x">y</a>),
       "<svg></svg>", %(<p style="color:red">y</p>), %(<img src="data:image/png,x">), %(<p id="x">y</p>),
       %(<code class="evil">c</code>), "<h1>x</h1>", "<!-- x --><p>y</p>"].each do |unsafe|
        expect_raises(Spec::AssertionFailed) { assert_safe(unsafe, "self-check") }
      end
    end

    it "has one file per case PLAN.md lists" do
      %w(script img-onerror javascript-tab javascript-newline javascript-entities data-href data-img svg-script
        math-mglyph-style style-element meta-refresh form iframe-srcdoc base object unclosed-img unclosed-a
        nested-script-split style-attribute srcset noscript-title-breakout textarea-breakout title-breakout
        comment-bang comment-dash).each do |name|
        File.exists?("spec/fixtures/xss/#{name}.html").should be_true, "missing #{name}.html"
      end
    end

    files.each do |path|
      it "neutralizes #{File.basename(path)}" do
        html = File.read(path)
        output = clean(html)
        assert_safe(output, path)
        Sanitizer.round_trip!(output)
        clean(output).should eq output
      end
    end

    # libxml2 differs between macOS and Alpine, so the lexbor pass must hold the line by itself.
    it "is neutralized by the lexbor pass alone" do
      files.each { |path| assert_safe(Sanitizer.pass2(File.read(path), URI.parse(BASE)), "pass 2 of #{path}") }
    end
  end

  describe "pass 3" do
    it "refuses HTML that does not serialize to itself" do
      expect_raises(Sanitizer::Refused) { Sanitizer.round_trip!("<p><div>x</div></p>") }
      expect_raises(Sanitizer::Refused) { Sanitizer.round_trip!("<table>text</table>") }
      Sanitizer.round_trip!("<p>x</p><div>y</div>")
    end

    it "makes clean refuse a pass-2 result that is not stable" do
      clean("<p>fine</p>").should eq "<p>fine</p>"
      Sanitizer.after_pass2_for_specs!(->(html : String) { html + "<pre>\n\nx</pre>" })
      expect_raises(Sanitizer::Refused) { clean("<p>fine</p>") }
    end

    it "lets only the test environment change pass 2's result" do
      previous = ENV["MARTEN_ENV"]?
      begin
        ENV["MARTEN_ENV"] = "production"
        production = Marten::Conf::Env.new
        production.id # cache it before ENV is restored
      ensure
        previous ? (ENV["MARTEN_ENV"] = previous) : ENV.delete("MARTEN_ENV")
      end
      expect_raises(Exception, /test environment/) do
        Sanitizer.after_pass2_for_specs!(->(html : String) { html }, production.not_nil!)
      end
    end
  end

  describe ".clean" do
    it "keeps allowed markup" do
      html = %(<p>p <em>em</em> <strong>st</strong> <b>b</b> <i>i</i> <u>u</u> <s>s</s> <del>d</del> <ins>n</ins> ) +
             %(<sub>1</sub> <sup>2</sup> <mark>m</mark> <small>sm</small> <abbr title="HyperText">HT</abbr> ) +
             %(<cite>c</cite> <q>q</q> <kbd>k</kbd> <samp>sa</samp> <var>v</var> <time datetime="2026-11-23">t</time> ) +
             %(<span>sp</span></p><br><hr><h2>2</h2><h3>3</h3><h4>4</h4><h5>5</h5><h6>6</h6>) +
             %(<blockquote>bq</blockquote><pre><code class="language-crystal">x = 1</code></pre>) +
             %(<ul><li>a</li></ul><ol start="3"><li>b</li></ol><dl><dt>t</dt><dd>d</dd></dl>) +
             %(<table><caption>c</caption><thead><tr><th colspan="2">h</th></tr></thead>) +
             %(<tbody><tr><td rowspan="2">d</td></tr></tbody><tfoot><tr><td>f</td></tr></tfoot></table>) +
             %(<details><summary>su</summary>de</details><div>dv</div>)
      clean(html).should eq html
    end

    it "keeps figures and images with their original absolute URL" do
      clean(%(<figure><img src="https://img.example/a.png?w=1&amp;h=2" alt="A" width="640" height="480"><figcaption>c</figcaption></figure>))
        .should eq %(<figure><img src="https://img.example/a.png?w=1&amp;h=2" alt="A" width="640" height="480" loading="lazy" decoding="async"><figcaption>c</figcaption></figure>)
    end

    it "turns h1 into h2" do
      clean("<h1>Title</h1><h1 class=x>Again</h1>").should eq "<h2>Title</h2><h2>Again</h2>"
    end

    it "gives every link rel and target and resolves relative URLs" do
      clean(%(<a href="/about">a</a> <a href="next">n</a> <a href="mailto:me@example.test">m</a> <a name="x">plain</a>))
        .should eq %(<a href="https://example.test/about" rel="noopener noreferrer nofollow" target="_blank">a</a> ) +
                   %(<a href="https://example.test/post/next" rel="noopener noreferrer nofollow" target="_blank">n</a> ) +
                   %(<a href="mailto:me@example.test" rel="noopener noreferrer nofollow" target="_blank">m</a> plain)
      clean(%(<img src="pic.png" alt="">)).should eq %(<img src="https://example.test/post/pic.png" alt="" loading="lazy" decoding="async">)
    end

    it "drops a bad URL but keeps the link text, and drops the image" do
      clean(%(<p><a href="javascript:alert(1)">text</a><img src="javascript:alert(1)" alt="gone"></p>)).should eq "<p>text</p>"
    end

    it "removes 1×1 and 0-sized images (tracking pixels)" do
      clean(%(<img src="https://t.example/p.gif" width="1" height="1"><img src="https://t.example/q.gif" width="0">) +
            %(<img src="https://t.example/r.gif" height="1"><p>x</p>)).should eq "<p>x</p>"
      clean(%(<img src="https://t.example/s.gif" width="10" height="1">)).should eq ""
      clean(%(<img src="https://t.example/s.gif" width="10" height="20">)).should contain("s.gif")
    end

    it "reads width and height as a browser does before looking for tracking pixels" do
      clean(%(<img src="https://t.example/a.gif" width=" 1 " height=" 1 "><img src="https://t.example/b.gif" width="1px" ) +
            %(height="1px"><img src="https://t.example/c.gif" width="0.5"><p>x</p>)).should eq "<p>x</p>"
      clean(%(<img src="https://t.example/d.png" width="640px" height=" 480 ">))
        .should eq %(<img src="https://t.example/d.png" width="640" height="480" loading="lazy" decoding="async">)
      clean(%(<table><tr><td colspan=" 2 " rowspan="3x">x</td></tr></table>)).should contain(%(<td colspan="2" rowspan="3">))
      clean(%(<ol start=" -2 "><li>x</li></ol>)).should eq %(<ol start="-2"><li>x</li></ol>)
      clean(%(<img src="https://t.example/e.png" width="100%" height="1%">))
        .should eq %(<img src="https://t.example/e.png" loading="lazy" decoding="async">) # a percentage is no pixel count
    end

    it "keeps a carriage return written as &#13; as a line break" do
      clean("<p>a&#13;b&#13;\nc</p>").should eq "<p>a\nb\nc</p>"
      clean(%(<p><abbr title="x&#13;y">t</abbr></p>)).should eq %(<p><abbr title="x\ny">t</abbr></p>)
    end

    it "keeps only language- classes on code and pre" do
      clean(%(<pre class="language-c++ fancy"><code class="language-c#">x</code></pre><p class="language-x">p</p>))
        .should eq %(<pre class="language-c++"><code class="language-c#">x</code></pre><p>p</p>)
    end

    it "replaces a video embed from a known host by a link" do
      clean(%(<iframe src="https://www.youtube.com/embed/abc" width="560"></iframe><iframe src="https://evil.example/x"></iframe>))
        .should eq %(<a href="https://www.youtube.com/embed/abc" rel="noopener noreferrer nofollow" target="_blank">https://www.youtube.com/embed/abc</a>)
      clean(%(<iframe src="//player.vimeo.com/video/1"></iframe>)).should contain(%(href="https://player.vimeo.com/video/1"))
    end

    it "replaces a video, embed or object from a known host by a link, and leaves no element for others" do
      clean(%(<video src="https://player.vimeo.com/video/2" controls></video>))
        .should eq %(<a href="https://player.vimeo.com/video/2" rel="noopener noreferrer nofollow" target="_blank">https://player.vimeo.com/video/2</a>)
      clean(%(<embed src="https://www.youtube.com/v/abc">)).should contain(%(href="https://www.youtube.com/v/abc"))
      clean(%(<object data="https://www.youtube.com/v/def"></object>)).should contain(%(href="https://www.youtube.com/v/def"))
      clean(%(<video src="https://evil.example/v.mp4">Fallback</video><embed src="https://evil.example/x">)).should eq "Fallback"
    end

    # Owner-reported after Phase 3.1: a heading's permalink (an icon link) showed its URL as text.
    it "drops a link that shows nothing instead of writing its URL into it" do
      clean(%(<h3>Ego<a href="#ego" aria-label="permalink"><svg viewBox="0 0 16 16"><path d="M4 9"></path></svg></a></h3>))
        .should eq "<h3>Ego</h3>"
      clean(%(<p>a<a href="https://example.test/x"> </a>b<a href="https://example.test/y"></a></p>)).should eq "<p>ab</p>"
      clean(%(<h2><a href="#x" aria-hidden="true">#</a> Title</h2>)).should eq "<h2> Title</h2>"
    end

    it "keeps links with text or an image, and bare URLs written as their own text" do
      link = %( rel="noopener noreferrer nofollow" target="_blank")
      clean(%(<p><a href="#fn-1">1</a> <a href="/x"><img src="/i.png" alt=""></a></p>)).should eq \
        %(<p><a href="#{BASE}#fn-1"#{link}>1</a> <a href="https://example.test/x"#{link}><img src="https://example.test/i.png" alt="" loading="lazy" decoding="async"></a></p>)
      bare = %(<p><a href="https://example.test/a#b"#{link}>https://example.test/a#b</a></p>)
      clean(bare).should eq bare
    end

    it "removes a permalink's URL that an earlier sanitizer wrote as its text (resanitize)" do
      url = "#{BASE}#ego"
      clean(%(<h3>Ego<a href="#{url}" rel="noopener noreferrer nofollow" target="_blank">#{url}</a></h3>)).should eq "<h3>Ego</h3>"
    end

    it "keeps text that looks like markup as text" do
      clean("<p>1 &lt; 2 &amp;&amp; 3 &gt; 2, &lt;script&gt;</p>").should eq "<p>1 &lt; 2 &amp;&amp; 3 &gt; 2, &lt;script&gt;</p>"
    end

    it "keeps code blocks that start with a blank line stable" do
      output = clean("<pre>\n\n  indented\n</pre>")
      Sanitizer.round_trip!(output)
      output.should contain("  indented")
    end

    it "changes nothing when run on its own output" do
      sample = File.read("spec/fixtures/xss/unclosed-a.html") + "<h1>t</h1><p>a<img src=b.png width=5>" +
               %(<iframe src="https://youtu.be/x"></iframe><table><td>c)
      once = clean(sample)
      clean(once).should eq once
    end

    it "returns an empty string for empty input" do
      clean("").should eq ""
      clean("   ").should eq ""
    end
  end

  describe ".url" do
    it "drops a URL whose port does not fit in Int32, and the article around it stays" do
      base = URI.parse("https://example.test/")
      Fetching::Sanitizer.url("http://example.test:99999999999/x", base, {"http", "https"}).should be_nil
      html = Fetching::Sanitizer.clean(%(<p>A <a href="http://example.test:99999999999/">link</a> here.</p>), base.to_s)
      html.should eq "<p>A link here.</p>" # the link without a usable href is unwrapped
    end
  end

  describe ".summary" do
    it "is plain text without tags, scripts or entities" do
      Sanitizer.summary(%(<p>Hello &amp; <b>world</b></p><script>alert(1)</script><style>p{}</style><p>Next&nbsp;one</p>))
        .should eq "Hello & world Next one"
    end

    it "is at most 300 characters" do
      summary = Sanitizer.summary("<p>#{"word " * 200}</p>")
      summary.size.should eq 300
      summary.should end_with("…")
      Sanitizer.summary("<p>short</p>").should eq "short"
    end
  end
end
