require "../spec_helper"
require "log/spec"

private def resolve(peer, forwarded_for, trusted)
  Accounts::ClientIP.resolve(peer, forwarded_for, trusted)
end

describe Accounts::ClientIP do
  trusted = ["10.0.0.1", "172.16.0.0/12"]

  it "takes a direct client's peer and ignores its X-Forwarded-For" do
    resolve("203.0.113.5", "6.6.6.6", trusted).should eq "203.0.113.5"
    resolve("203.0.113.5", nil, trusted).should eq "203.0.113.5"
  end

  it "takes the entry before one trusted proxy" do
    resolve("10.0.0.1", "203.0.113.5", trusted).should eq "203.0.113.5"
    resolve("10.0.0.1", " 203.0.113.5 ", trusted).should eq "203.0.113.5"
  end

  it "skips two trusted proxies" do
    resolve("10.0.0.1", "203.0.113.5, 172.16.4.4", trusted).should eq "203.0.113.5"
  end

  it "ignores what a client wrote into the header itself" do
    resolve("10.0.0.1", "6.6.6.6, 203.0.113.5", trusted).should eq "203.0.113.5"
    resolve("10.0.0.1", "10.0.0.1, 203.0.113.5", trusted).should eq "203.0.113.5"
  end

  it "does not trust a private or loopback peer for being one" do
    resolve("192.168.1.10", "6.6.6.6", trusted).should eq "192.168.1.10"
    resolve("127.0.0.1", "6.6.6.6", trusted).should eq "127.0.0.1"
    resolve("172.32.0.1", "6.6.6.6", trusted).should eq "172.32.0.1" # just outside 172.16.0.0/12
  end

  it "ends the walk at garbage and takes the peer, never the leftmost entry" do
    resolve("10.0.0.1", "203.0.113.5, garbage", trusted).should eq "10.0.0.1"
    resolve("10.0.0.1", "203.0.113.5, 1.2.3.4:80", trusted).should eq "10.0.0.1"
    resolve("10.0.0.1", "203.0.113.5,,", trusted).should eq "10.0.0.1"
    resolve("10.0.0.1", "", trusted).should eq "10.0.0.1"
    resolve("10.0.0.1", nil, trusted).should eq "10.0.0.1"
  end

  it "takes the peer when every entry is trusted" do
    resolve("10.0.0.1", "172.16.0.2, 172.20.9.9", trusted).should eq "10.0.0.1"
  end

  it "trusts nobody with an empty list" do
    resolve("10.0.0.1", "203.0.113.5", [] of String).should eq "10.0.0.1"
  end

  it "handles IPv6 peers, entries and networks" do
    v6 = ["fd00::/8", "::1"]
    resolve("fd00::1", "2001:db8::5", v6).should eq "2001:db8::5"
    resolve("::1", "2001:db8::5, fd12::7", v6).should eq "2001:db8::5"
    resolve("fe80::1", "2001:db8::5", v6).should eq "fe80::1"
    resolve("::ffff:10.0.0.1", "203.0.113.5", trusted).should eq "::ffff:10.0.0.1"
  end

  it "ignores a malformed trusted entry" do
    resolve("10.0.0.1", "203.0.113.5", ["10.0.0.1/40", "10.0.0.1/", "10.0.0.1/-0", "nonsense"]).should eq "10.0.0.1"
    resolve("10.0.0.1", "203.0.113.5", ["10.0.0.0/8"]).should eq "203.0.113.5"
    resolve("10.0.0.1", "203.0.113.5", ["0.0.0.0/0"]).should eq "10.0.0.1" # every entry trusted
  end

  describe "the middleware" do
    it "strips X-Forwarded-For and X-Forwarded-Proto from an untrusted peer and warns once" do
      Accounts::ClientIP::Middleware.warned = false
      Hedgerow.settings.trusted_proxies = ["10.0.0.1"]
      previous_proto = Marten.settings.use_x_forwarded_proto
      Marten.settings.use_x_forwarded_proto = true
      middleware = Accounts::ClientIP::Middleware.new

      Log.capture do |logs|
        2.times do
          raw = ::HTTP::Request.new("GET", "/", ::HTTP::Headers{
            "Host" => "127.0.0.1", "X-Spec-Peer" => "203.0.113.9",
            "X-Forwarded-For" => "6.6.6.6", "X-Forwarded-Proto" => "https",
          })
          request = Marten::HTTP::Request.new(raw)
          middleware.call(request, -> { Marten::HTTP::Response.new("ok") })
          request.headers["X-Forwarded-For"]?.should be_nil
          request.headers["X-Forwarded-Proto"]?.should be_nil
          request.secure?.should be_false
          request.client_ip_address.should eq "203.0.113.9"
        end
        logs.check(:warn, /HEDGEROW_TRUSTED_PROXIES/)
        logs.empty
      end

      raw = ::HTTP::Request.new("GET", "/", ::HTTP::Headers{
        "Host" => "127.0.0.1", "X-Spec-Peer" => "10.0.0.1",
        "X-Forwarded-For" => "203.0.113.5", "X-Forwarded-Proto" => "https",
      })
      request = Marten::HTTP::Request.new(raw)
      middleware.call(request, -> { Marten::HTTP::Response.new("ok") })
      request.client_ip_address.should eq "203.0.113.5"
      request.secure?.should be_true
    ensure
      Marten.settings.use_x_forwarded_proto = previous_proto == true
      Hedgerow.settings.trusted_proxies = [] of String
    end
  end
end
