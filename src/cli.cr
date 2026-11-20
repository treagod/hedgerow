require "./project"

require "marten/cli"
require "marten_stimulus/cli"
require "marten_lucide/cli"

# Ensure SQLite minimum version check (ADR-0005) and incremental auto_vacuum (ADR-0025)
# run right before migrations execute, without touching the database on --help or invalid flags.
class Marten::CLI::Manage::Command::Migrate
  def run
    conn = Marten::DB::Connection.get(db || Marten::DB::Connection::DEFAULT_CONNECTION_NAME)
    Hedgerow::DB::Dialect.prepare_database!(conn)
    previous_def
  end
end
