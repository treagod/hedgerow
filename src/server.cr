require "./project"
require "marten/cli"

Marten.setup
Hedgerow::DB::Dialect.prepare_database!

if Hedgerow.settings.migrate_on_start?
  Marten::DB::Management::Migrations::Runner.new(Marten::DB::Connection.default).execute
end

if Marten.env.test? && ENV["HEDGEROW_E2E"]? == "1"
  Fetching::SafeHTTP.allow_loopback_for_specs!(4599)
end

Marten.apply_execution_context_parallelism
Marten::Server.setup

Process.on_terminate do
  Marten::Log.info { "Shutting down" }
  Marten::Server.stop
end

Marten::Log.info { "Hedgerow listening on #{Marten::Server.addresses.join(", ")}" }
Marten::Server.start
