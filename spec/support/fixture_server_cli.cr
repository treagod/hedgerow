require "./fixture_server"

port = ENV["FIXTURE_SERVER_PORT"]?.try(&.to_i?) || 4599
server = HedgerowTest::FixtureServer.new(
  fixtures_root: File.expand_path("spec/fixtures"),
  host: "127.0.0.1",
  port: port
)

Process.on_terminate do
  server.close
  exit 0
end

puts "Fixture server listening on #{server.url}"
STDOUT.flush
server.listen
