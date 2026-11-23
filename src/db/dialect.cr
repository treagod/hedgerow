# Backend-specific database helpers (ADR-0005, ADR-0025).
#
# Per ADR-0005, this file is the ONLY place in the codebase permitted to check
# which database backend (SQLite or PostgreSQL) is in use or to run backend-specific SQL.
module Hedgerow
  module DB
    module Dialect
      MIN_SQLITE_MAJOR =  3
      MIN_SQLITE_MINOR = 37

      # Configures a Marten database settings object from `DATABASE_URL` and optional
      # `DATABASE_PASSWORD`. Resets connection fields first because Marten's `db.from_url`
      # leaves prior host/port/user/password intact when switching to SQLite.
      def self.configure_database(
        db : Marten::Conf::GlobalSettings::Database,
        url : String,
        password : String? = nil,
      ) : Nil
        db.host = nil
        db.port = nil
        db.user = nil
        db.password = nil
        db.options = {} of String => String

        db.from_url(url)

        if db.backend == Marten::DB::Connection::POSTGRESQL_ID && password && !password.empty?
          db.password = password
        end
      end

      # Ensures SQLite meets the minimum version required by ADR-0005 (3.37+, Marten 0.7's minimum).
      def self.check_sqlite_version!(version_str : String) : Nil
        parts = version_str.strip.split(".")
        major = parts[0]?.try(&.to_i?)
        minor = parts[1]?.try(&.to_i?)

        if major.nil? || minor.nil? ||
           major < MIN_SQLITE_MAJOR ||
           (major == MIN_SQLITE_MAJOR && minor < MIN_SQLITE_MINOR)
          raise "SQLite #{version_str} is not supported; Hedgerow requires SQLite #{MIN_SQLITE_MAJOR}.#{MIN_SQLITE_MINOR} or newer (ADR-0005)."
        end
      end

      # Prepares the database before the first migration runs:
      # - SQLite: checks version >= 3.37 (ADR-0005) and sets `auto_vacuum = INCREMENTAL`
      #   on a brand-new database with no tables yet (ADR-0025).
      # - PostgreSQL: no-op.
      def self.prepare_database!(conn : Marten::DB::Connection::Base = Marten::DB::Connection.default) : Nil
        return unless conn.is_a?(Marten::DB::Connection::SQLite)

        conn.open do |connection|
          version = connection.scalar("SELECT sqlite_version()").as(String)
          check_sqlite_version!(version)

          auto_vacuum = connection.scalar("PRAGMA auto_vacuum").as(Int64)
          table_count = connection.scalar(
            "SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'"
          ).as(Int64)

          if table_count == 0 && auto_vacuum != 2
            connection.exec("PRAGMA auto_vacuum = INCREMENTAL")
            connection.exec("VACUUM")
          end
        end
      end

      # Test databases are named `test`, `e2e`, `*_test` or `*_e2e` (SQLite: the file name without
      # `.db`). bin/e2e-server applies the same rule.
      TEST_DATABASE_NAME = /(\A|_)(test|e2e)\z/

      # Resets a test database cleanly before running migrations in specs. Checks the database the
      # connection actually opened: a test configuration can still carry a development DATABASE_URL.
      def self.reset_test_database!(conn : Marten::DB::Connection::Base) : Nil
        raise "Refusing to reset non-test database '#{conn.alias}'" unless conn.test_database?

        case conn
        when Marten::DB::Connection::PostgreSQL
          conn.open do |connection|
            check_test_database_name!(connection.scalar("SELECT current_database()").as(String))
            connection.exec("DROP SCHEMA public CASCADE")
            connection.exec("CREATE SCHEMA public")
          end
        when Marten::DB::Connection::SQLite
          conn.open do |connection|
            file = connection.scalar("SELECT file FROM pragma_database_list WHERE name = 'main'").as(String)
            check_test_database_name!(File.basename(file, ".db"), file)
            tables = [] of String
            connection.query("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'") do |rs|
              rs.each { tables << rs.read(String) }
            end
            unless tables.empty?
              connection.exec("PRAGMA foreign_keys = OFF")
              begin
                tables.each { |table| connection.exec(%(DROP TABLE IF EXISTS "#{table.gsub('"', "\"\"")}")) }
              ensure
                connection.exec("PRAGMA foreign_keys = ON")
              end
            end
          end
        end
      end

      private def self.check_test_database_name!(name : String, shown : String = name) : Nil
        return if TEST_DATABASE_NAME.matches?(name)

        raise "Refusing to reset '#{shown}': test database names are test, e2e, *_test or *_e2e"
      end
    end
  end
end
