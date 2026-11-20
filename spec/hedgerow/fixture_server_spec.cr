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
end
