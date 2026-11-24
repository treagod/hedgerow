require "../spec_helper"

private def body_of(size : Int32) : String
  prefix = "email=admin%40example.test&password=wrong+password%21&pad="
  prefix + "x" * (size - prefix.bytesize)
end

# A multipart OPML upload of exactly *size* bytes: one feed, padded with whitespace after the root.
private def opml_upload(size : Int32) : {String, String}
  boundary = "hedgerow-spec-boundary"
  build = ->(content : String) do
    io = IO::Memory.new
    HTTP::FormData.build(io, boundary) do |form|
      form.file("file", IO::Memory.new(content), HTTP::FormData::FileMetadata.new(filename: "subscriptions.opml"))
    end
    io.to_s
  end
  opml = %(<?xml version="1.0" encoding="UTF-8"?><opml version="2.0"><body><outline xmlUrl="https://a.test/feed"/></body></opml>)
  {build.call(opml + " " * (size - build.call(opml).bytesize)), "multipart/form-data; boundary=#{boundary}"}
end

describe "Request body size (ADR-0017)" do
  it "accepts 2 MiB and answers 400 to one byte more" do
    SpecAccounts.create_user("admin@example.test", admin: true)
    Marten.settings.request_max_body_size.should eq 2 * 1024 * 1024
    limit = 2 * 1024 * 1024

    ok = Browser.new.post("/sign-in", body_of(limit))
    ok.status.should eq 422

    too_big = Browser.new.post("/sign-in", body_of(limit + 1))
    too_big.status.should eq 400
  end

  it "accepts an OPML upload of 2 MiB and answers 400 to one byte more" do
    user = SpecAccounts.create_user("user@example.test")
    browser = Browser.new.sign_in_as(user)
    limit = 2 * 1024 * 1024
    body, type = opml_upload(limit)
    body.bytesize.should eq limit
    browser.post("/opml/import", body, headers: {"Content-Type" => type}).status.should eq 200
    user.subscriptions.all.count.should eq 1

    body, type = opml_upload(limit + 1)
    browser.post("/opml/import", body, headers: {"Content-Type" => type}).status.should eq 400
  end
end
