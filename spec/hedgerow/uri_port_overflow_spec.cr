require "../spec_helper"

# src/ext/crystal_uri_port_overflow.cr: a port beyond Int32 is a URI::Error, as every caller expects.
describe "URI.parse with a huge port" do
  it "raises URI::Error, not OverflowError" do
    expect_raises(URI::Error, /bad port/) { URI.parse("http://example.test:99999999999/x") }
    expect_raises(URI::Error) { URI.parse("https://example.test/").resolve("//example.test:4294967296/") }
  end

  it "still reads every port that fits, up to Int32" do
    URI.parse("http://example.test:8080/").port.should eq 8080
    URI.parse("http://example.test:2147483647/").port.should eq 2_147_483_647
  end
end
