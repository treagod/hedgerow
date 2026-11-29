require "./project"

Marten.setup
Hedgerow::Settings.log_insecure_http_warning
Hedgerow::DB::Dialect.prepare_database!

if Hedgerow.settings.migrate_on_start?
  Marten::DB::Management::Migrations::Runner.new(Marten::DB::Connection.default).execute
end

if Marten.env.test? && ENV["HEDGEROW_E2E"]? == "1"
  Fetching::SafeHTTP.allow_loopback_for_specs!(4599)
  # No DNS in e2e either (ADR-0020): the fixture server is an IP literal, and fixture entries that
  # link to *.example hosts become pending full texts (ADR-0012) that must fail here, not on the network.
  Fetching::SafeHTTP.resolver = ->(host : String) { [] of String }
  # Playwright signs up and signs in dozens of users from 127.0.0.1; the limits have their own specs.
  Marten.settings.throttle.as(MartenThrottle::Settings).enabled = false
end

# HEDGEROW_WORKER=inline (default): fetch feeds in a fiber of this process (ADR-0007).
worker = Fetching::Worker.start

Marten.apply_execution_context_parallelism
Marten::Server.setup

Process.on_terminate do
  Marten::Log.info { "Shutting down" }
  worker.try &.stop # the fetches in flight finish and release their claims
  Marten::Server.stop
end

Marten::Log.info { "Hedgerow listening on #{Marten::Server.addresses.join(", ")}" }
Marten::Server.start
