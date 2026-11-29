require "./fixture_server"

port = ENV["FIXTURE_SERVER_PORT"]?.try(&.to_i?) || 4599
host = ENV["FIXTURE_SERVER_HOST"]? || "127.0.0.1" # a LAN address, to try the fixtures with bin/dev
server = HedgerowTest::FixtureServer.new(
  fixtures_root: File.expand_path("spec/fixtures"),
  host: host,
  port: port
)

Process.on_terminate do
  server.close
  exit 0
end

puts "Fixture server listening on http://#{host}:#{server.port}"
STDOUT.flush
server.listen
