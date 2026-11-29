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
      # `HEDGEROW_DATABASE_PASSWORD`. Resets connection fields first because Marten's `db.from_url`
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

      BUSY_ATTEMPTS = 3

      # Runs *block* (a whole transaction) again when SQLite answers SQLITE_BUSY, at most three
      # times in all (ADR-0005 rule 7). The short sleep lets the fiber holding the lock finish.
      def self.retry_busy(&)
        attempt = 1
        loop do
          return yield
        rescue error : SQLite3::Exception
          raise error unless error.code & 0xff == 5 && attempt < BUSY_ATTEMPTS # SQLITE_BUSY and its extended codes
          attempt += 1
          sleep 50.milliseconds
        end
      end

      # SQLite: hands the free pages back to the file system (ADR-0025). PostgreSQL's autovacuum
      # needs nothing from Hedgerow.
      def self.incremental_vacuum(conn : Marten::DB::Connection::Base = Marten::DB::Connection.default) : Nil
        return unless conn.is_a?(Marten::DB::Connection::SQLite)

        conn.open(&.exec("PRAGMA incremental_vacuum"))
      end

      # `bin/manage vacuum`: a full VACUUM on SQLite, which also switches a database created without
      # incremental mode to it (ADR-0025). Returns false on PostgreSQL, where there is nothing to do.
      def self.vacuum(conn : Marten::DB::Connection::Base = Marten::DB::Connection.default) : Bool
        return false unless conn.is_a?(Marten::DB::Connection::SQLite)

        conn.open do |connection|
          connection.exec("PRAGMA auto_vacuum = INCREMENTAL")
          connection.exec("VACUUM")
        end
        true
      end

      # Pages the database file holds but does not use: SQLite's free list; 0 on PostgreSQL.
      def self.free_pages(conn : Marten::DB::Connection::Base = Marten::DB::Connection.default) : Int64
        return 0_i64 unless conn.is_a?(Marten::DB::Connection::SQLite)

        conn.open(&.scalar("PRAGMA freelist_count").as(Int64))
      end

      # Whether the database keeps a free list of its own that Hedgerow empties (SQLite).
      def self.free_list?(conn : Marten::DB::Connection::Base = Marten::DB::Connection.default) : Bool
        conn.is_a?(Marten::DB::Connection::SQLite)
      end

      # The test exception of ADR-0020: turns incremental vacuum off, as on a database created
      # before ADR-0025, so a spec can show that `vacuum` converts it. Nothing to do on PostgreSQL.
      def self.disable_incremental_for_specs!(conn : Marten::DB::Connection::Base = Marten::DB::Connection.default) : Nil
        raise "Dialect.disable_incremental_for_specs! may only be called in the test environment" unless Marten.env.test?
        return unless conn.is_a?(Marten::DB::Connection::SQLite)

        conn.open do |connection|
          connection.exec("PRAGMA auto_vacuum = NONE")
          connection.exec("VACUUM")
        end
      end

      # The indexes of *table* as the database has them, name => columns in index order, unique
      # constraints included. For specs that check the live schema (ADR-0018).
      def self.index_columns(table : String, conn : Marten::DB::Connection::Base = Marten::DB::Connection.default) : Hash(String, Array(String))
        sql = case conn
              when Marten::DB::Connection::SQLite
                "SELECT il.name, ii.name FROM pragma_index_list(?) il JOIN pragma_index_info(il.name) ii ORDER BY il.name, ii.seqno"
              else
                "SELECT i.relname, a.attname FROM pg_index x JOIN pg_class i ON i.oid = x.indexrelid " \
                "JOIN pg_class t ON t.oid = x.indrelid JOIN pg_attribute a ON a.attrelid = t.oid AND a.attnum = ANY(x.indkey) " \
                "WHERE t.relname = $1 ORDER BY i.relname, array_position(x.indkey::int2[], a.attnum)"
              end
        indexes = Hash(String, Array(String)).new { |hash, name| hash[name] = [] of String }
        conn.open do |connection|
          connection.query_all(sql, table, as: {String, String}).each { |(name, column)| indexes[name] << column }
        end
        indexes
      end

      # Whether the plan of *sql* reads a whole table, for specs that check that list queries use an
      # index (Phase 1.4). SQLite: a `SCAN` of a table. PostgreSQL: a `Seq Scan`, or no `Index Cond` on
      # *bound* (a walk over a whole index): `user_id` for the user's rows.
      def self.full_scan?(sql : String, args : Array, conn : Marten::DB::Connection::Base = Marten::DB::Connection.default,
                          bound : String = "user_id") : Bool
        text = plan(sql, args, conn)
        if conn.is_a?(Marten::DB::Connection::SQLite)
          # A `SCAN` of a co-routine reads a subquery's rows (Marten's COUNT wraps one), not a table.
          coroutines = text.lines.compact_map(&.lchop?("CO-ROUTINE "))
          return text.lines.any? { |step| step.lchop?("SCAN ").try { |name| !coroutines.includes?(name.split(' ').first) } }
        end
        text.includes?("Seq Scan") || !text.matches?(/Index Cond: .*#{Regex.escape(bound)}/)
      end

      # Whether the plan of *sql* seeks into an index of `user_entries` with `<column> <op> ?` (`<` or
      # `>`, a cursor), instead of walking the user's rows up to it (Phase 1.4 specs).
      def self.seeks?(sql : String, args : Array, column : String, op : Char, conn : Marten::DB::Connection::Base = Marten::DB::Connection.default) : Bool
        text = plan(sql, args, conn)
        if conn.is_a?(Marten::DB::Connection::SQLite)
          text.each_line.any?(&.matches?(/\ASEARCH user_entries USING .*\(.*\b#{column}#{Regex.escape(op.to_s)}\?/))
        else
          text.matches?(/Index Cond: .*\b#{column}(, \w+\))? #{Regex.escape(op.to_s)} /)
        end
      end

      # Whether the plan of *sql* reads `user_entries` from an index alone, without its rows.
      def self.index_only?(sql : String, args : Array, conn : Marten::DB::Connection::Base = Marten::DB::Connection.default) : Bool
        text = plan(sql, args, conn)
        if conn.is_a?(Marten::DB::Connection::SQLite)
          steps = text.each_line.select(&.includes?(" user_entries ")).to_a
          !steps.empty? && steps.all?(&.includes?("USING COVERING INDEX"))
        else
          text.includes?("Index Only Scan") && !text.includes?("Heap Scan")
        end
      end

      # The plan of *sql*, one step per line: SQLite's `EXPLAIN QUERY PLAN` details, PostgreSQL's
      # `EXPLAIN`. `?` placeholders are rewritten for PostgreSQL, which plans tiny spec tables with
      # sequential or bitmap scans whatever the indexes, so it is asked with both turned off: what is
      # left shows which index it can use and how far (`Index Cond`).
      def self.plan(sql : String, args : Array, conn : Marten::DB::Connection::Base = Marten::DB::Connection.default) : String
        values = args.map(&.as(::DB::Any))
        if conn.is_a?(Marten::DB::Connection::SQLite)
          details = conn.open(&.query_all("EXPLAIN QUERY PLAN #{sql}", args: values, as: {Int64, Int64, Int64, String}))
          return details.map(&.[3]).join('\n')
        end

        number = 0
        sql = sql.gsub("?") { "$#{number += 1}" }
        conn.open do |connection|
          connection.exec("SET enable_seqscan = off")
          connection.exec("SET enable_bitmapscan = off")
          begin
            connection.query_all("EXPLAIN #{sql}", args: values, as: String).join('\n')
          ensure
            connection.exec("RESET enable_seqscan")
            connection.exec("RESET enable_bitmapscan")
          end
        end
      end

      # Whether the database gives free pages back incrementally (SQLite `auto_vacuum = 2`).
      def self.incremental?(conn : Marten::DB::Connection::Base = Marten::DB::Connection.default) : Bool
        return true unless conn.is_a?(Marten::DB::Connection::SQLite)

        conn.open(&.scalar("PRAGMA auto_vacuum").as(Int64)) == 2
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
