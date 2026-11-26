require "../spec_helper"

describe Hedgerow::Settings do
  describe "DATABASE_URL and HEDGEROW_DATABASE_PASSWORD" do
    it "configures PostgreSQL from DATABASE_URL without HEDGEROW_DATABASE_PASSWORD" do
      db = Marten::Conf::GlobalSettings::Database.new("default")
      Hedgerow::DB::Dialect.configure_database(db, "postgres://hedgerow@localhost:5434/hedgerow_test", nil)

      db.backend.should eq Marten::DB::Connection::POSTGRESQL_ID
      db.host.should eq "localhost"
      db.port.should eq 5434
      db.user.should eq "hedgerow"
      db.name.should eq "hedgerow_test"
      db.password.should be_nil
    end

    it "merges HEDGEROW_DATABASE_PASSWORD into a PostgreSQL DATABASE_URL" do
      db = Marten::Conf::GlobalSettings::Database.new("default")
      Hedgerow::DB::Dialect.configure_database(db, "postgres://hedgerow@localhost:5434/hedgerow_test", "s3cr3t")

      db.backend.should eq Marten::DB::Connection::POSTGRESQL_ID
      db.user.should eq "hedgerow"
      db.password.should eq "s3cr3t"
      db.name.should eq "hedgerow_test"
    end

    it "does not leak prior PostgreSQL fields or HEDGEROW_DATABASE_PASSWORD onto SQLite" do
      db = Marten::Conf::GlobalSettings::Database.new("default")
      Hedgerow::DB::Dialect.configure_database(db, "postgres://hedgerow:old@db.internal:5432/hedgerow", "oldpass")
      Hedgerow::DB::Dialect.configure_database(
        db,
        "sqlite://./tmp/test.db?journal_mode=wal&busy_timeout=5000&foreign_keys=true",
        "ignored_for_sqlite"
      )

      db.backend.should eq Marten::DB::Connection::SQLITE_ID
      db.name.should eq "./tmp/test.db"
      db.host.should be_nil
      db.port.should be_nil
      db.user.should be_nil
      db.password.should be_nil
      db.options["journal_mode"].should eq "wal"
      db.options["busy_timeout"].should eq "5000"
      db.options["foreign_keys"].should eq "true"
    end
  end

  describe "SQLite options and PRAGMAs" do
    it "applies query-string options and sets auto_vacuum = INCREMENTAL on a new SQLite database" do
      Dir.mkdir_p("tmp")
      path = "tmp/spec_sqlite_#{Random::Secure.hex(6)}.db"
      url = "sqlite://./#{path}?journal_mode=wal&busy_timeout=5000&foreign_keys=true"

      begin
        db_config = Marten::Conf::GlobalSettings::Database.new("spec_sqlite")
        Hedgerow::DB::Dialect.configure_database(db_config, url)
        conn = Marten::DB::Connection::SQLite.new(db_config)

        Hedgerow::DB::Dialect.prepare_database!(conn)

        conn.open do |connection|
          connection.scalar("PRAGMA auto_vacuum").as(Int64).should eq 2_i64
          connection.scalar("PRAGMA journal_mode").as(String).downcase.should eq "wal"
          connection.scalar("PRAGMA busy_timeout").as(Int64).should eq 5000_i64
          connection.scalar("PRAGMA foreign_keys").as(Int64).should eq 1_i64
        end

        # Reopen fresh connection to confirm auto_vacuum persisted on disk.
        reopened = Marten::DB::Connection::SQLite.new(db_config)
        reopened.open do |connection|
          connection.scalar("PRAGMA auto_vacuum").as(Int64).should eq 2_i64
        end
      ensure
        ["", "-wal", "-shm"].each do |suffix|
          File.delete?(path + suffix)
        end
      end
    end

    it "raises on SQLite older than 3.37 with a message naming the version" do
      {"3.36.0", "3.35.5", "3.24.0"}.each do |old|
        expect_raises(Exception, /#{Regex.escape(old)}/) do
          Hedgerow::DB::Dialect.check_sqlite_version!(old)
        end
      end

      Hedgerow::DB::Dialect.check_sqlite_version!("3.37.0")
      Hedgerow::DB::Dialect.check_sqlite_version!("3.46.1")
      Hedgerow::DB::Dialect.check_sqlite_version!("4.0.0")
    end
  end

  describe "test database reset" do
    it "refuses an ordinary SQLite database in specs and in bin/e2e-server, keeping its rows" do
      Dir.mkdir_p("tmp")
      path = "tmp/spec_ordinary_#{Random::Secure.hex(6)}.db"
      url = "sqlite://./#{path}"
      begin
        DB.open("sqlite3://./#{path}") do |db|
          db.exec("CREATE TABLE sentinel (note TEXT)")
          db.exec("INSERT INTO sentinel (note) VALUES ('keep me')")
        end

        # Configured inside the test environment, like config/settings/test.cr with an inherited URL.
        config = Marten::Conf::GlobalSettings::Database.new("ordinary")
        config.with_target_env(Marten::Conf::Env::TEST) { Hedgerow::DB::Dialect.configure_database(config, url) }
        conn = Marten::DB::Connection::SQLite.new(config)
        conn.test_database?.should be_true
        expect_raises(Exception, /Refusing to reset '.*#{Regex.escape(File.basename(path))}'/) do
          Hedgerow::DB::Dialect.reset_test_database!(conn)
        end

        error = IO::Memory.new
        status = Process.run("bin/e2e-server", env: {"E2E_DATABASE_URL" => url}, output: Process::Redirect::Close, error: error)
        status.success?.should be_false
        error.to_s.should contain("Refusing to reset database './#{path}'")

        DB.open("sqlite3://./#{path}") do |db|
          db.scalar("SELECT note FROM sentinel").should eq "keep me"
        end
      ensure
        ["", "-wal", "-shm"].each { |suffix| File.delete?(path + suffix) }
      end
    end

    it "accepts only test database names" do
      %w(test e2e hedgerow_test hedgerow_e2e).each { |name| Hedgerow::DB::Dialect::TEST_DATABASE_NAME.matches?(name).should be_true }
      %w(hedgerow latest test_copy hedgerow-test).each { |name| Hedgerow::DB::Dialect::TEST_DATABASE_NAME.matches?(name).should be_false }
    end
  end

  describe "production configuration" do
    it "raises naming HEDGEROW_SECRET_KEY when missing or blank" do
      config = Marten::Conf::GlobalSettings.new
      expect_raises(Marten::Conf::Errors::InvalidConfiguration, /HEDGEROW_SECRET_KEY/) do
        Hedgerow::Settings.configure_production!(config, {"HEDGEROW_ALLOWED_HOSTS" => "rss.example.test"})
      end

      expect_raises(Marten::Conf::Errors::InvalidConfiguration, /HEDGEROW_SECRET_KEY/) do
        Hedgerow::Settings.configure_production!(
          config,
          {"HEDGEROW_SECRET_KEY" => "   ", "HEDGEROW_ALLOWED_HOSTS" => "rss.example.test"}
        )
      end
    end

    it "raises naming HEDGEROW_ALLOWED_HOSTS when missing or empty" do
      config = Marten::Conf::GlobalSettings.new
      expect_raises(Marten::Conf::Errors::InvalidConfiguration, /HEDGEROW_ALLOWED_HOSTS/) do
        Hedgerow::Settings.configure_production!(config, {"HEDGEROW_SECRET_KEY" => "super-secret"})
      end

      expect_raises(Marten::Conf::Errors::InvalidConfiguration, /HEDGEROW_ALLOWED_HOSTS/) do
        Hedgerow::Settings.configure_production!(
          config,
          {"HEDGEROW_SECRET_KEY" => "super-secret", "HEDGEROW_ALLOWED_HOSTS" => " , , "}
        )
      end
    end

    it "configures production settings when required variables are present" do
      config = Marten::Conf::GlobalSettings.new
      Hedgerow::Settings.configure_production!(
        config,
        {
          "HEDGEROW_SECRET_KEY"    => "prod-secret-value",
          "HEDGEROW_ALLOWED_HOSTS" => "rss.example.test, reader.example.test",
        }
      )

      config.debug?.should be_false
      config.host.should eq "0.0.0.0"
      config.secret_key.should eq "prod-secret-value"
      config.allowed_hosts.should eq ["rss.example.test", "reader.example.test"]
      config.middleware.should contain Marten::Middleware::AssetServing
      config.assets.manifests.should eq ["src/manifest.json"]
    end

    # Prefixed, so a Meridian (Podman) secret of that name cannot collide with another app's
    # (ADR-0016, renamed in Phase 1.6); the unprefixed name is not read.
    it "takes the PostgreSQL password from HEDGEROW_DATABASE_PASSWORD only" do
      env = {
        "HEDGEROW_SECRET_KEY"    => "prod-secret-value",
        "HEDGEROW_ALLOWED_HOSTS" => "rss.example.test",
        "DATABASE_URL"           => "postgres://hedgerow@db.example.test:5432/hedgerow",
      }
      config = Marten::Conf::GlobalSettings.new
      Hedgerow::Settings.configure_production!(config, env.merge({"HEDGEROW_DATABASE_PASSWORD" => "s3cr3t"}))
      config.databases.first.password.should eq "s3cr3t"

      config = Marten::Conf::GlobalSettings.new
      Hedgerow::Settings.configure_production!(config, env.merge({"DATABASE_PASSWORD" => "s3cr3t"}))
      config.databases.first.password.should be_nil
    end
  end

  describe "ADR-0016 environment settings" do
    it "loads defaults and parses environment overrides" do
      defaults = Hedgerow::Settings.new
      Hedgerow::Settings.load_from_env(defaults, {} of String => String)
      defaults.trusted_proxies.should be_empty
      defaults.insecure_http?.should be_false
      defaults.registration.should eq "invite"
      defaults.worker.should eq "inline"
      defaults.migrate_on_start?.should be_true
      defaults.fetch_interval_minutes.should eq 30
      defaults.fetch_concurrency.should eq 4
      defaults.allowed_private_networks.should be_empty
      defaults.keep_read_days.should eq 60
      defaults.keep_unread_days.should eq 180
      defaults.max_subscriptions.should eq 1000
      defaults.default_time_zone.should eq "UTC"
      defaults.contact_url.should be_nil

      custom = Hedgerow::Settings.new
      Hedgerow::Settings.load_from_env(
        custom,
        {
          "HEDGEROW_TRUSTED_PROXIES"          => "10.0.0.1, 172.16.0.0/12",
          "HEDGEROW_INSECURE_HTTP"            => "true",
          "HEDGEROW_REGISTRATION"             => "OPEN",
          "HEDGEROW_WORKER"                   => "External",
          "HEDGEROW_MIGRATE_ON_START"         => "false",
          "HEDGEROW_FETCH_INTERVAL_MINUTES"   => "15",
          "HEDGEROW_FETCH_CONCURRENCY"        => "0",
          "HEDGEROW_ALLOWED_PRIVATE_NETWORKS" => "nas.lan, 192.168.1.0/24",
          "HEDGEROW_KEEP_READ_DAYS"           => "30",
          "HEDGEROW_KEEP_UNREAD_DAYS"         => "90",
          "HEDGEROW_MAX_SUBSCRIPTIONS"        => "500",
          "HEDGEROW_DEFAULT_TIME_ZONE"        => "Europe/Berlin",
          "HEDGEROW_CONTACT_URL"              => "https://example.test/contact",
        }
      )
      custom.trusted_proxies.should eq ["10.0.0.1", "172.16.0.0/12"]
      custom.insecure_http?.should be_true
      custom.registration.should eq "open"
      custom.worker.should eq "external"
      custom.migrate_on_start?.should be_false
      custom.fetch_interval_minutes.should eq 15
      custom.fetch_concurrency.should eq 4 # non-positive falls back to default
      custom.allowed_private_networks.should eq ["nas.lan", "192.168.1.0/24"]
      custom.keep_read_days.should eq 30
      custom.keep_unread_days.should eq 90
      custom.max_subscriptions.should eq 500
      custom.default_time_zone.should eq "Europe/Berlin"
      custom.contact_url.should eq "https://example.test/contact"

      expect_raises(Marten::Conf::Errors::InvalidConfiguration, /HEDGEROW_DEFAULT_TIME_ZONE.*Europe\/Berln/) do
        Hedgerow::Settings.load_from_env(Hedgerow::Settings.new, {"HEDGEROW_DEFAULT_TIME_ZONE" => "Europe/Berln"})
      end

      Hedgerow::Settings.normalize_assets_url(nil).should eq "/assets/"
      Hedgerow::Settings.normalize_assets_url("https://cdn.example.test/static").should eq "https://cdn.example.test/static/"
    end
  end

  describe "Lucide icons (ADR-0015)" do
    it "pins Lucide 1.37.0 and renders icons from the local cache" do
      Marten.settings.lucide.as(MartenLucide::Settings).version.should eq "1.37.0"
      rendered = Marten::Template::Template.new("{% lucide \"inbox\" %}").render
      rendered.should contain("<svg")
      rendered.should contain("lucide-inbox")
    end
  end

  describe "Fetching::SafeHTTP test loopback stub" do
    it "records the allowed loopback port in the test environment and rejects non-test environments" do
      Fetching::SafeHTTP.allowed_loopback_port.should be_nil
      Fetching::SafeHTTP.allow_loopback_for_specs!(4599)
      Fetching::SafeHTTP.allowed_loopback_port.should eq 4599

      previous_env = ENV["MARTEN_ENV"]?
      begin
        ENV["MARTEN_ENV"] = "production"
        prod_env = Marten::Conf::Env.new
        prod_env.id # cache id before restoring ENV
        ENV["MARTEN_ENV"] = "development"
        dev_env = Marten::Conf::Env.new
        dev_env.id
      ensure
        if previous_env
          ENV["MARTEN_ENV"] = previous_env
        else
          ENV.delete("MARTEN_ENV")
        end
      end

      expect_raises(Exception, /test environment/) do
        Fetching::SafeHTTP.allow_loopback_for_specs!(4599, env: prod_env)
      end

      expect_raises(Exception, /test environment/) do
        Fetching::SafeHTTP.allow_loopback_for_specs!(4599, env: dev_env)
      end

      expect_raises(ArgumentError) do
        Fetching::SafeHTTP.allow_loopback_for_specs!(0)
      end
    end
  end
end
