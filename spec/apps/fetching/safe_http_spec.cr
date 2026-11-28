require "../../spec_helper"
require "../../support/fixture_server"

private alias SafeHTTP = Fetching::SafeHTTP

private def with_fixtures(loopback = true, &)
  server = HedgerowTest::FixtureServer.new.start
  SafeHTTP.allow_loopback_for_specs!(server.port) if loopback
  yield server
ensure
  server.try &.close
end

private def fetch(url : String, within : Time::Span = 5.seconds, **options)
  SafeHTTP.get(url, Time.instant + within, **options)
end

private def expect_kind(kind : String, &)
  error = expect_raises(SafeHTTP::Error) { yield }
  error.kind.should eq kind
end

private def resolve_with(names : Hash(String, Array(String)))
  SafeHTTP.resolver = ->(host : String) { names[host]? || [] of String }
end

private def redirect_to(server, to : String, code = 302) : String
  server.url("/redirect/#{code}?#{URI::Params.encode({"to" => to})}")
end

private def slow(server, ms : Int32, to : String? = nil) : String
  params = {"ms" => ms.to_s}
  to.try { |t| params["to"] = t }
  server.url("/slow?#{URI::Params.encode(params)}")
end

describe Fetching::SafeHTTP do
  describe ".public_address?" do
    not_public = {
      "unspecified"            => ["0.0.0.0", "0.1.2.3", "::"],
      "loopback"               => ["127.0.0.1", "127.255.255.254", "::1"],
      "private"                => ["10.0.0.1", "172.16.0.1", "172.31.255.255", "192.168.1.1"],
      "link-local"             => ["169.254.169.254", "169.254.0.1", "fe80::1"],
      "carrier-grade NAT"      => ["100.64.0.1", "100.127.255.254"],
      "unique local"           => ["fc00::1", "fd12:3456::1", "fd00:ec2::254"],
      "multicast"              => ["224.0.0.1", "239.255.255.250", "ff02::1"],
      "broadcast and reserved" => ["255.255.255.255", "240.0.0.1"],
      "documentation"          => ["192.0.2.1", "198.51.100.7", "203.0.113.9", "2001:db8::1", "3fff::1"],
      "benchmarking"           => ["198.18.0.1", "198.19.255.255", "2001:2::1"],
      "IETF protocol"          => ["192.0.0.8"],
      "IPv4-mapped"            => ["::ffff:10.0.0.1", "::ffff:127.0.0.1", "::ffff:169.254.169.254", "::ffff:a00:1"],
      "NAT64"                  => ["64:ff9b::a00:1", "64:ff9b::7f00:1", "64:ff9b:1::5db8:d822"],
      "6to4 of a private one"  => ["2002:a00:1::1", "2002:7f00:1::"],
      "IPv4-compatible"        => ["::a00:1", "::7f00:1"],
      "not an address"         => ["", "example.test", "10.0.0", "1.2.3.4.5", "fe80::1%en0"],
    }
    not_public.each do |range, addresses|
      it "refuses #{range}" do
        addresses.each { |ip| SafeHTTP.public_address?(ip).should be_false, "#{ip} counted as public" }
      end
    end

    it "accepts public addresses, also mapped and NAT64 forms of them" do
      ["93.184.216.34", "1.1.1.1", "172.32.0.1", "100.128.0.1", "192.0.3.1", "2606:4700::1111",
       "::ffff:93.184.216.34", "64:ff9b::5db8:d822", "2002:5db8:d822::1"].each do |ip|
        SafeHTTP.public_address?(ip).should be_true, "#{ip} counted as not public"
      end
    end
  end

  describe "IP literals" do
    it "parses every notation and refuses loopback without asking the resolver" do
      SafeHTTP.resolver = ->(host : String) { raise "resolver called for #{host}" }
      %w(http://2130706433/ http://0x7f000001/ http://0177.0.0.1/ http://127.1/ http://[::1]/
        http://0/ http://0x/ http://0x7f.1/ http://[::ffff:127.0.0.1]/ http://127.0.0.1./ http://[::ffff:7f00:1]/).each do |url|
        expect_kind("blocked") { fetch(url) }
      end
    end

    it "refuses numeric hosts it cannot parse and IPv6 zone ids" do
      %w(http://1.2.3.4.5/ http://4294967296/ http://08.0.0.1/ http://1.256.0.1/ http://[fe80::1%25en0]/).each do |url|
        expect_kind("bad-url") { fetch(url) }
      end
    end
  end

  describe "host names" do
    it "refuses a name when any resolved address is private" do
      resolve_with({"mixed.example" => ["93.184.216.34", "10.0.0.5"], "intranet.example" => ["10.0.0.5"]})
      expect_kind("blocked") { fetch("http://mixed.example/") }
      expect_kind("blocked") { fetch("http://intranet.example/") }
    end

    it "connects to the checked address and sends the name as Host" do
      with_fixtures do |server|
        lookups = 0
        SafeHTTP.resolver = ->(host : String) {
          lookups += 1
          host == "feeds.example" ? ["127.0.0.1"] : [] of String
        }
        result = fetch("http://feeds.example:#{server.port}/echo")
        result.status.should eq 200
        JSON.parse(result.text)["Host"].should eq "feeds.example:#{server.port}"
        lookups.should eq 1
      end
    end

    it "reports a name without an address as dns" do
      expect_kind("dns") { fetch("http://nowhere.example/") }
    end

    it "lets the deadline cover the DNS lookup" do
      SafeHTTP.resolver = ->(host : String) { sleep 2.seconds; ["93.184.216.34"] }
      started = Time.instant
      expect_kind("timeout") { fetch("http://slow-dns.example/", 300.milliseconds) }
      (Time.instant - started).should be < 1.second
    end
  end

  describe "redirects" do
    it "checks every hop again" do
      with_fixtures do |server|
        resolve_with({"localhost" => ["127.0.0.1"]})
        ["http://127.0.0.1:1/", "http://localhost/", "http://169.254.169.254/latest/", "http://[::1]:#{server.port}/echo"].each do |target|
          expect_kind("blocked") { fetch(redirect_to(server, target)) }
        end
        expect_kind("bad-url") { fetch(redirect_to(server, "file:///etc/passwd")) }
      end
    end

    it "follows five redirects and refuses six" do
      with_fixtures do |server|
        five = (1..5).reduce(server.url("/echo")) { |to, _| redirect_to(server, to) }
        fetch(five).status.should eq 200
        expect_kind("redirects") { fetch(redirect_to(server, five)) }
        expect_kind("redirects") { fetch(five, max_redirects: 4) }
      end
    end

    it "returns the final URL and the chain with each hop's status" do
      with_fixtures do |server|
        second = redirect_to(server, "/echo", 302)
        first = redirect_to(server, second, 301)
        result = fetch(first)
        result.url.to_s.should eq server.url("/echo")
        result.redirects.map { |hop| {hop.status, hop.url.to_s} }.should eq [{301, first}, {302, second}]
      end
    end

    it "does not follow a redirect without a Location as one" do
      with_fixtures do |server|
        result = fetch(server.url("/redirect/302?nothing=1"))
        result.status.should eq 302
        result.redirects.should be_empty
      end
    end
  end

  describe "URLs" do
    it "refuses credentials and schemes other than http and https" do
      with_fixtures do |server|
        expect_kind("bad-url") { fetch("http://user:secret@127.0.0.1:#{server.port}/echo") }
        expect_kind("bad-url") { fetch("http://user@127.0.0.1:#{server.port}/echo") }
      end
      %w(ftp://example.test/ file:///etc/passwd gopher://example.test/ javascript:alert(1) data:text/plain,x
        //example.test/ /relative http:/// mailto:a@example.test).each do |url|
        expect_kind("bad-url") { fetch(url) }
      end
    end

    it "refuses control characters and spaces in the host, before any lookup or request" do
      with_fixtures do |server|
        lookups = 0
        SafeHTTP.resolver = ->(host : String) { lookups += 1; ["127.0.0.1"] }
        ["/echo\r\nX-Injected: 1", "/echo\nx", "/echo\tx", "/echo\0x", "/echo\u007Fx", "/echo?q=\r\nX: 1"].each do |path|
          expect_kind("bad-url") { fetch("http://feeds.example:#{server.port}#{path}") }
        end
        expect_kind("bad-url") { fetch("http://feeds\r\n.example:#{server.port}/echo") }
        expect_kind("bad-url") { fetch("http://feeds example:#{server.port}/echo") }
        lookups.should eq 0
        server.request_count("/echo").should eq 0
      end
    end

    it "refuses a redirect whose Location holds a control character" do
      with_fixtures do |server|
        expect_kind("bad-url") { fetch(redirect_to(server, "/echo\tx")) }
        expect_kind("bad-url") { fetch(redirect_to(server, "/echo?q=\tx")) }
      end
    end

    it "percent-encodes spaces and non-ASCII in the request target, on every hop" do
      with_fixtures do |server|
        fetch(server.url("/echo/a b?q=Grüße x")).headers["X-Request-Target"].should eq "/echo/a%20b?q=Gr%C3%BC%C3%9Fe%20x"
        fetch(redirect_to(server, "/echo/a b?q=ü")).headers["X-Request-Target"].should eq "/echo/a%20b?q=%C3%BC"
      end
    end

    it "refuses ports outside 1 to 65535 and malformed redirect targets" do
      with_fixtures do |server|
        %w(0 65536 99999999999999999999).each do |port|
          expect_kind("bad-url") { fetch("http://127.0.0.1:#{port}/") }
          expect_kind("bad-url") { fetch(redirect_to(server, "http://127.0.0.1:#{port}/")) }
        end
      end
    end

    it "refuses plain HTTP with https_only" do
      with_fixtures do |server|
        expect_kind("bad-url") { fetch(server.url("/echo"), https_only: true) }
      end
    end
  end

  describe "limits" do
    it "has the limits of ADR-0008" do
      SafeHTTP::FEED_BYTES.should eq 5 * 1024 * 1024
      SafeHTTP::IMAGE_BYTES.should eq 10 * 1024 * 1024
      SafeHTTP::MAX_REDIRECTS.should eq 5
      SafeHTTP::CONNECT_TIMEOUT.should eq 10.seconds
      SafeHTTP::READ_TIMEOUT.should eq 20.seconds
    end

    it "refuses a body over the limit" do
      with_fixtures do |server|
        fetch(server.url("/big?bytes=#{SafeHTTP::FEED_BYTES}")).body.size.should eq SafeHTTP::FEED_BYTES
        expect_kind("too-large") { fetch(server.url("/big?bytes=#{SafeHTTP::FEED_BYTES + 1}")) }
        expect_kind("too-large") { fetch(server.url("/big?bytes=11"), max_bytes: 10) }
      end
    end

    it "applies the limit to the decoded body of a compressed response" do
      with_fixtures do |server|
        wire = IO::Memory.new
        Compress::Gzip::Writer.open(wire) { |gzip| gzip.write(Bytes.new(6 * 1024 * 1024)) }
        wire.size.should be < SafeHTTP::FEED_BYTES
        expect_kind("too-large") { fetch(server.url("/gzip?bytes=#{6 * 1024 * 1024}")) }
        fetch(server.url("/gzip?bytes=#{1024 * 1024}")).body.should eq Bytes.new(1024 * 1024)
      end
    end

    it "stops a slow response at the deadline" do
      with_fixtures do |server|
        started = Time.instant
        expect_kind("timeout") { fetch(slow(server, 3000), 300.milliseconds) }
        (Time.instant - started).should be < 1.second
      end
    end

    it "lets the deadline cover a whole chain of slow redirects" do
      with_fixtures do |server|
        chain = (1..4).reduce(server.url("/echo")) { |to, _| slow(server, 300, to) }
        started = Time.instant
        expect_kind("timeout") { fetch(chain, 800.milliseconds) }
        (Time.instant - started).should be_close(800.milliseconds, 300.milliseconds)
      end
    end

    it "shares one deadline between calls" do
      with_fixtures do |server|
        deadline = Time.instant + 1.second
        SafeHTTP.get(slow(server, 600), deadline).status.should eq 200
        expect_kind("timeout") { SafeHTTP.get(slow(server, 600), deadline) }
        (Time.instant - (deadline - 1.second)).should be < 1300.milliseconds
      end
    end

    it "stops two concurrent calls with one deadline together" do
      with_fixtures do |server|
        deadline = Time.instant + 500.milliseconds
        done = Channel(String).new
        2.times do
          spawn do
            SafeHTTP.get(slow(server, 3000), deadline)
            done.send "finished"
          rescue error : SafeHTTP::Error
            done.send error.kind
          end
        end
        2.times { done.receive.should eq "timeout" }
        (Time.instant - deadline).should be < 300.milliseconds
      end
    end

    it "refuses a deadline that has already passed" do
      with_fixtures do |server|
        expect_kind("timeout") { SafeHTTP.get(server.url("/echo"), Time.instant - 1.second) }
      end
    end
  end

  describe "HEDGEROW_ALLOWED_PRIVATE_NETWORKS" do
    around_each do |example|
      Hedgerow.settings.allowed_private_networks = [
        "192.168.1.0/24", "NAS.lan", "fd12:3456::/48", "nat64.lan", "64:ff9b:1::/48",
        "127.0.0.0/8", "169.254.0.0/16", "fe80::/10", "fd00:ec2::254", "100.100.100.200", "0.0.0.0/8", "::1",
      ]
      example.run
    ensure
      Hedgerow.settings.allowed_private_networks = [] of String
    end

    it "lets a listed CIDR and a listed name pass" do
      SafeHTTP.allowed?("feeds.example", "192.168.1.20", 80, allow_private: true).should be_true
      SafeHTTP.allowed?("feeds.example", "fd12:3456::5", 80, allow_private: true).should be_true
      SafeHTTP.allowed?("nas.lan", "10.9.9.9", 80, allow_private: true).should be_true
      SafeHTTP.allowed?("NAS.LAN.", "10.9.9.9", 80, allow_private: true).should be_true
    end

    it "refuses an unlisted private address" do
      SafeHTTP.allowed?("other.lan", "10.9.9.9", 80, allow_private: true).should be_false
      SafeHTTP.allowed?("feeds.example", "192.168.2.20", 80, allow_private: true).should be_false
    end

    it "ignores the list when a call asks for public addresses only" do
      SafeHTTP.allowed?("nas.lan", "10.9.9.9", 80, allow_private: false).should be_false
      SafeHTTP.allowed?("feeds.example", "192.168.1.20", 80, allow_private: false).should be_false
      SafeHTTP.allowed?("feeds.example", "93.184.216.34", 80, allow_private: false).should be_true
    end

    it "refuses loopback, link-local and metadata addresses even when listed" do
      ["127.0.0.1", "::1", "::ffff:127.0.0.1", "169.254.169.254", "fe80::1", "fd00:ec2::254",
       "100.100.100.200", "::ffff:100.100.100.200", "0.0.0.0", "::"].each do |ip|
        SafeHTTP.allowed?("nas.lan", ip, 80, allow_private: true).should be_false, "#{ip} passed"
      end
    end

    # RFC 8215 local-use NAT64: where the IPv4 address sits depends on the deployment, so the whole
    # prefix is refused, even when listed.
    it "refuses the local-use NAT64 prefix even when listed" do
      ["64:ff9b:1::a9fe:a9fe", "64:ff9b:1::7f00:1", "64:ff9b:1:ffff::1"].each do |ip|
        SafeHTTP.allowed?("nat64.lan", ip, 80, allow_private: true).should be_false, "#{ip} passed"
      end
    end

    it "dials the checked address for a listed name or network, and nothing else" do
      with_fixtures do |server|
        dialed = [] of String
        SafeHTTP.dialer = ->(address : Socket::IPAddress, timeout : Time::Span) do
          dialed << address.address
          SafeHTTP::DIALER.call(Socket::IPAddress.new("127.0.0.1", server.port), timeout)
        end

        resolve_with({"nas.lan" => ["10.0.0.5"], "feeds.example" => ["192.168.1.20"], "other.lan" => ["10.0.0.6"],
                      "nat64.lan" => ["64:ff9b:1::a9fe:a9fe"]})
        JSON.parse(fetch("http://nas.lan/echo").text)["Host"].should eq "nas.lan"
        JSON.parse(fetch("http://feeds.example/echo").text)["Host"].should eq "feeds.example"
        fetch("http://[fd12:3456::5]:8080/echo").status.should eq 200
        dialed.should eq ["10.0.0.5", "192.168.1.20", "fd12:3456::5"]

        expect_kind("blocked") { fetch("http://other.lan/echo") }
        expect_kind("blocked") { fetch("http://nat64.lan/echo") }
        expect_kind("blocked") { fetch("http://nas.lan/echo", allow_private: false) }
        resolve_with({"nas.lan" => ["169.254.169.254"]})
        expect_kind("blocked") { fetch("http://nas.lan/echo") }
        dialed.size.should eq 3
      end
    end

    it "refuses loopback end to end even when listed" do
      with_fixtures(loopback: false) do |server|
        resolve_with({"nas.lan" => ["127.0.0.1"]})
        expect_kind("blocked") { fetch(server.url("/echo")) }
        expect_kind("blocked") { fetch("http://nas.lan:#{server.port}/echo") }
      end
    end
  end

  describe ".allow_loopback_for_specs!" do
    it "allows exactly 127.0.0.1 on that port" do
      SafeHTTP.allow_loopback_for_specs!(4599)
      SafeHTTP.allowed?("x", "127.0.0.1", 4599, allow_private: true).should be_true
      SafeHTTP.allowed?("x", "127.0.0.1", 4600, allow_private: true).should be_false
      SafeHTTP.allowed?("x", "127.0.0.2", 4599, allow_private: true).should be_false
      SafeHTTP.allowed?("x", "::1", 4599, allow_private: true).should be_false
      SafeHTTP.allowed?("x", "10.0.0.1", 4599, allow_private: true).should be_false
    end
  end

  describe "the request" do
    it "sends the User-Agent of ADR-0008 and no cookies or referrer" do
      with_fixtures do |server|
        headers = JSON.parse(fetch(server.url("/echo"), headers: HTTP::Headers{"If-None-Match" => %("v1")}).text)
        headers["User-Agent"].should eq "Hedgerow/#{Hedgerow::VERSION} (feed reader)"
        headers["If-None-Match"].should eq %("v1")
        headers.as_h.has_key?("Cookie").should be_false
        headers.as_h.has_key?("Referer").should be_false

        Hedgerow.settings.contact_url = "https://example.test/about"
        headers = JSON.parse(fetch(server.url("/echo")).text)
        headers["User-Agent"].should eq "Hedgerow/#{Hedgerow::VERSION} (feed reader; +https://example.test/about)"
      ensure
        Hedgerow.settings.contact_url = nil
      end
    end

    it "keeps its own Host, User-Agent, Accept-Encoding and Connection over the caller's" do
      with_fixtures do |server|
        headers = HTTP::Headers{"Host" => "other.example", "User-Agent" => "spoof/1.0", "Accept-Encoding" => "identity",
                                "Connection" => "keep-alive", "Accept" => "image/*"}
        echo = JSON.parse(fetch(server.url("/echo"), headers: headers).text)
        echo["Host"].should eq "127.0.0.1:#{server.port}"
        echo["User-Agent"].should eq SafeHTTP.user_agent
        echo["Accept-Encoding"].should eq "gzip, deflate"
        echo["Connection"].should eq "close"
        echo["Accept"].should eq "image/*"
      end
    end

    it "reads the version from shard.yml" do
      Hedgerow::VERSION.should eq File.read("shard.yml")[/^version: (\S+)$/m, 1]
    end
  end

  describe "#text" do
    it "converts ISO-8859-1 named in the XML declaration or in Content-Type" do
      with_fixtures do |server|
        fetch(server.url("/feeds/latin1.xml")).text.should contain("Grüße aus Köln")
        type = URI::Params.encode({"content_type" => "text/plain; charset=ISO-8859-1"})
        fetch(server.url("/text/latin1.txt?#{type}")).text.should eq "Grüße aus Köln\n"
      end
    end

    it "returns a UTF-8 body with umlauts and emoji byte for byte" do
      with_fixtures do |server|
        original = File.read("spec/fixtures/text/utf8.txt")
        result = fetch(server.url("/text/utf8.txt"))
        result.text.to_slice.should eq original.to_slice
        result.body.should eq original.to_slice
      end
    end

    it "keeps a UTF-8 byte order mark, byte for byte" do
      with_fixtures do |server|
        original = File.read("spec/fixtures/text/utf8-bom.txt")
        original.to_slice[0, 3].should eq Bytes[0xEF, 0xBB, 0xBF]
        type = URI::Params.encode({"content_type" => "text/plain; charset=utf-8"})
        fetch(server.url("/text/utf8-bom.txt?#{type}")).text.to_slice.should eq original.to_slice
        fetch(server.url("/text/utf8-bom.txt?content_type=text/plain")).text.to_slice.should eq original.to_slice
      end
    end

    it "reads the labels browsers treat as windows-1252 as windows-1252" do
      body = Bytes[0x93, 0x80, 0x20, 0x31, 0x32, 0x94, 0x20, 0xFC] # “€ 12” ü
      {"iso-8859-1", "ISO-8859-1", "latin1", "us-ascii", "windows-1252"}.each do |charset|
        result = Fetching::SafeHTTP::Result.new(200, HTTP::Headers{"Content-Type" => "text/plain; charset=#{charset}"},
          body, URI.parse("https://feeds.example/"), [] of Fetching::SafeHTTP::Redirect)
        result.text.should eq("“€ 12” ü"), charset
      end
    end

    it "replaces invalid bytes and survives an unknown charset" do
      with_fixtures do |server|
        type = URI::Params.encode({"content_type" => "text/plain; charset=x-nonsense"})
        fetch(server.url("/text/latin1.txt?#{type}")).text.should eq "Gr��e aus K�ln\n"
      end
    end
  end
end
