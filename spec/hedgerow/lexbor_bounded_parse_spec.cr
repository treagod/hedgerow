require "../spec_helper"

private def quickly(&)
  started = Time.instant
  yield
  (Time.instant - started).should be < 2.seconds
end

# src/ext/lexbor_bounded_parse.cr: lexbor's parse is quadratic in nesting depth, in the options of
# one <select> and in the attributes of one tag; `Lexbor::Parser.bounded` refuses all three, and a
# page of more nodes than memory should hold.
describe "Lexbor::Parser.bounded" do
  it "builds the same tree as Lexbor::Parser.new, across many chunks" do
    pages = Dir.glob("spec/fixtures/extraction/*/page.html").map { |path| File.read(path) }
    pages << "<!doctype html><title>t</title><p a=1 a=2>#{"Grüße, Hecke. " * 500}<!-- #{"c" * 3000} -->" \
             "<script>#{"if (a < b) {}\n" * 300}</script><table><b>x<tr><td>cell</table>"
    pages.each do |html|
      bounded = Lexbor::Parser.bounded(html)
      plain = Lexbor::Parser.new(html)
      bounded.to_html.should eq plain.to_html
      bounded.free
      plain.free
    end
  end

  it "parses nesting up to the depth limit and refuses one element more" do
    # html and body are open too.
    Lexbor::Parser.bounded("<div>" * 254 + "x").free
    expect_raises(Lexbor::LibError, /elements open/) { Lexbor::Parser.bounded("<div>" * 255 + "x") }
    Lexbor::Parser.bounded("<div>" * 20, max_depth: 22).free
    expect_raises(Lexbor::LibError) { Lexbor::Parser.bounded("<div>" * 21, max_depth: 22) }
  end

  it "refuses deep nesting quickly, inside <template> and through misnested tags too" do
    quickly { expect_raises(Lexbor::LibError) { Lexbor::Parser.bounded("<div>" * 100_000) } }
    quickly { expect_raises(Lexbor::LibError) { Lexbor::Parser.bounded("<template>" + "<div>" * 100_000) } }
    quickly { expect_raises(Lexbor::LibError) { Lexbor::Parser.bounded("<b><div></b>x" * 100_000) } }
    quickly { Lexbor::Parser.bounded("<div></div>" * 100_000).free }
  end

  it "refuses more than 2,000 <option>, in any case, before parsing" do
    Lexbor::Parser.bounded("<select>" + "<option>x" * 2_000 + "</select>").free
    expect_raises(Lexbor::LibError, /option/) { Lexbor::Parser.bounded("<select>" + "<OPTION>x" * 2_001) }
    quickly { expect_raises(Lexbor::LibError) { Lexbor::Parser.bounded("<select>" + "<Option>" * 600_000) } }
    Lexbor::Parser.bounded("<optgroup></optgroup>" * 3_000).free # not an <option>
  end

  it "refuses a tag with more than 128 attributes, also one still being read across chunks" do
    names = (1..129).map { |i| "a#{i}" }
    Lexbor::Parser.bounded("<p #{names.first(128).join(' ')}>x</p>").free
    expect_raises(Lexbor::LibError, /attributes/) { Lexbor::Parser.bounded("<p #{names.join(' ')}>x</p>") }
    many = (1..400_000).join(' ') { |i| "a#{i.to_s(36)}" }
    quickly { expect_raises(Lexbor::LibError, /attributes/) { Lexbor::Parser.bounded("<div #{many}></div>") } }
    quickly { expect_raises(Lexbor::LibError, /attributes/) { Lexbor::Parser.bounded("<div" + " a" * 2_000_000 + ">") } }
    tag = "<br #{names.first(128).join(' ')}>"
    quickly { Lexbor::Parser.bounded(tag * (4_000_000 // tag.bytesize)).free } # the worst that passes
  end

  it "refuses a page of more than 300,000 nodes" do
    Lexbor::Parser.bounded("<b>x</b>" * 140_000).free # html, head and body are nodes too
    expect_raises(Lexbor::LibError, /nodes/) { Lexbor::Parser.bounded("<b>x</b>" * 150_001) }
    quickly { expect_raises(Lexbor::LibError, /nodes/) { Lexbor::Parser.bounded("<a>" * 1_700_000) } }
  end

  it "hands the tree back to lexbor for a later fragment parse" do
    doc = Lexbor::Parser.bounded("<div id=t></div>")
    doc.css("#t").first.inner_html = "<p>#{"x " * 200}</p>"
    doc.body.not_nil!.inner_html.should contain "<p>x x"
    doc.free
  end
end
