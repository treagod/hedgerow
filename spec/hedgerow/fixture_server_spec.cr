require "../spec_helper"
require "../support/fixture_server"
require "http/client"

describe HedgerowTest::FixtureServer do
  it "serves /health and fixture files, blocks path traversal, and tracks request counts" do
    Dir.mkdir_p("tmp/spec_fixtures")
    File.write("tmp/spec_fixtures/hello.txt", "hello world")
    server = HedgerowTest::FixtureServer.new(fixtures_root: "tmp/spec_fixtures").start

    begin
      health = HTTP::Client.get(server.url("/health"))
      health.status_code.should eq 200
      health.body.should eq "ok"

      res1 = HTTP::Client.get(server.url("/hello.txt"))
      res1.status_code.should eq 200
      res1.body.should eq "hello world"

      res2 = HTTP::Client.get(server.url("/hello.txt"))
      res2.status_code.should eq 200
      server.request_count("/hello.txt").should eq 2
      server.max_concurrency.should be >= 1

      missing = HTTP::Client.get(server.url("/missing.txt"))
      missing.status_code.should eq 404

      traversal = HTTP::Client.get(server.url("/../shard.yml"))
      traversal.status_code.should eq 404

      null_byte = HTTP::Client.get(server.url("/hello%00.txt"))
      null_byte.status_code.should eq 404

      # Verify overlapping concurrent requests are detected (max_concurrency >= 2).
      File.write("tmp/spec_fixtures/large.bin", "x" * 2_000_000)
      server.reset_stats!
      done = Channel(Int32).new(2)
      2.times do
        spawn do
          HTTP::Client.get(server.url("/large.bin")) do |res|
            # Pause briefly while body is streaming so both requests overlap on the server.
            sleep 50.milliseconds
            res.body_io.gets_to_end
            done.send(res.status_code)
          end
        end
      end
      2.times { done.receive.should eq 200 }
      server.request_count("/large.bin").should eq 2
      server.max_concurrency.should be >= 2
      server.max_concurrency_for("/large.bin").should be >= 2

      server.reset_stats!
      server.request_count("/hello.txt").should eq 0
    ensure
      server.close
      FileUtils.rm_rf("tmp/spec_fixtures")
    end
  end

  it "answers /status/<code>, /retry-after and /etag/<file>, and tracks concurrency per Host" do
    server = HedgerowTest::FixtureServer.new.start
    begin
      HTTP::Client.get(server.url("/status/418")).status_code.should eq 418
      retry = HTTP::Client.get(server.url("/retry-after?status=429&seconds=120"))
      retry.status_code.should eq 429
      retry.headers["Retry-After"].should eq "120"
      HTTP::Client.get(server.url("/retry-after?seconds=5")).status_code.should eq 503

      first = HTTP::Client.get(server.url("/etag/feeds/atom.xml"))
      first.status_code.should eq 200
      first.body.should contain "Hedgerow Test Feed"
      etag = first.headers["ETag"]
      first.headers["Last-Modified"]?.should_not be_nil
      HTTP::Client.get(server.url("/etag/feeds/atom.xml"), headers: HTTP::Headers{"If-None-Match" => etag}).status_code.should eq 304
      HTTP::Client.get(server.url("/etag/feeds/atom.xml"), headers: HTTP::Headers{"If-None-Match" => %("other")}).status_code.should eq 200
      HTTP::Client.get(server.url("/etag/..%2Fsupport%2Ffeeds.cr")).status_code.should eq 404

      server.reset_stats!
      done = Channel(Nil).new
      {"a.test", "a.test", "b.test"}.each do |host|
        spawn do
          HTTP::Client.get(server.url("/slow?ms=200"), headers: HTTP::Headers{"Host" => host})
          done.send(nil)
        end
      end
      3.times { done.receive }
      server.max_concurrency_for_host("a.test").should eq 2
      server.max_concurrency_for_host("b.test").should eq 1
    ensure
      server.close
    end
  end
end
