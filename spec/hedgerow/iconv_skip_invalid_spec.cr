require "../spec_helper"

# src/ext/crystal_iconv_skip_invalid.cr: decoding with `invalid: :skip` keeps every valid character.
describe "Decoding with invalid: :skip" do
  it "keeps the characters that cross the 1 KB output buffer" do
    [1023, 1024, 4095, 100_000].each do |size|
      bytes = Bytes.new(size, 'a'.ord.to_u8) + Bytes[0xC4, 'x'.ord.to_u8] # ISO-8859-1 "Äx"
      String.new(bytes, "ISO-8859-1", invalid: :skip).should eq "a" * size + "Äx"
    end
  end

  it "still skips invalid bytes, and only those" do
    bytes = Bytes.new(2000, 'a'.ord.to_u8) + "ä".to_slice + Bytes[0xFF, 0xFE] + "bc".to_slice
    String.new(bytes, "UTF-8", invalid: :skip).should eq "a" * 2000 + "äbc"
  end

  it "keeps a page labelled ISO-8859-1 whole in SafeHTTP::Result#text (read as windows-1252)" do
    body = File.open("spec/fixtures/extraction/latin1/page.html", &.getb_to_end)
    result = Fetching::SafeHTTP::Result.new(200, HTTP::Headers{"Content-Type" => "text/html"}, body,
      URI.parse("https://example.test/"), [] of Fetching::SafeHTTP::Redirect)
    result.text.should eq String.new(body, "WINDOWS-1252")
    result.text.should contain "oder gelegt"
  end
end
