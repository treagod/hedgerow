require "../spec_helper"

private def body_of(size : Int32) : String
  prefix = "email=admin%40example.test&password=wrong+password%21&pad="
  prefix + "x" * (size - prefix.bytesize)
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
end
