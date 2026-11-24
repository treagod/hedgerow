module Maintenance
  # `bin/manage vacuum`: a full VACUUM on SQLite (ADR-0025). Needs free disk space of the database's
  # size and blocks writes while it runs.
  class Vacuum < Marten::CLI::Manage::Command::Base
    def self.help : String
      "Run a full VACUUM on SQLite (needs free disk space of the database's size, blocks writes)."
    end

    def run
      print(Hedgerow::DB::Dialect.vacuum ? "Vacuumed the SQLite database." : "PostgreSQL: nothing to do, autovacuum handles it.")
    end
  end
end
