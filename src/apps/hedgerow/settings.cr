module Hedgerow
  # Application configuration read from environment variables (ADR-0016).
  class Settings < Marten::Conf::Settings
    namespace :hedgerow

    DEFAULT_DEV_DATABASE_URL  = "sqlite://./tmp/hedgerow.db?journal_mode=wal&busy_timeout=5000&foreign_keys=true"
    DEFAULT_TEST_DATABASE_URL = "sqlite://./tmp/test.db?journal_mode=wal&busy_timeout=5000&foreign_keys=true"
    DEFAULT_PROD_DATABASE_URL = "sqlite:///app/data/hedgerow.db?journal_mode=wal&busy_timeout=5000&foreign_keys=true"

    property trusted_proxies : Array(String) = [] of String
    property? insecure_http : Bool = false
    property registration : String = "invite"
    property worker : String = "inline"
    property? migrate_on_start : Bool = true
    property fetch_interval_minutes : Int32 = 30
    property fetch_concurrency : Int32 = 4
    property allowed_private_networks : Array(String) = [] of String
    property keep_read_days : Int32 = 60
    property keep_unread_days : Int32 = 180
    property max_subscriptions : Int32 = 1000
    property default_time_zone : String = "UTC"
    property contact_url : String? = nil

    def self.parse_csv(raw : String?) : Array(String)
      return [] of String if raw.nil?

      raw.split(",").map(&.strip).reject(&.empty?)
    end

    def self.parse_bool(raw : String?, default : Bool) : Bool
      return default if raw.nil? || raw.strip.empty?

      case raw.strip.downcase
      when "true", "1", "yes"
        true
      when "false", "0", "no"
        false
      else
        default
      end
    end

    def self.normalize_assets_url(raw : String?) : String
      value = raw.try(&.strip)
      return "/assets/" if value.nil? || value.empty?

      value.ends_with?("/") ? value : "#{value}/"
    end

    def self.parse_positive_int(raw : String?, default : Int32) : Int32
      value = raw.try(&.to_i?)
      value && value > 0 ? value : default
    end

    def self.load_from_env(settings : Settings, env = ENV) : Nil
      settings.trusted_proxies = parse_csv(env["HEDGEROW_TRUSTED_PROXIES"]?)
      settings.insecure_http = parse_bool(env["HEDGEROW_INSECURE_HTTP"]?, default: false)
      settings.registration = env["HEDGEROW_REGISTRATION"]?.try(&.strip.downcase).presence || "invite"
      settings.worker = env["HEDGEROW_WORKER"]?.try(&.strip.downcase).presence || "inline"
      settings.migrate_on_start = parse_bool(env["HEDGEROW_MIGRATE_ON_START"]?, default: true)
      settings.fetch_interval_minutes = parse_positive_int(env["HEDGEROW_FETCH_INTERVAL_MINUTES"]?, default: 30)
      settings.fetch_concurrency = parse_positive_int(env["HEDGEROW_FETCH_CONCURRENCY"]?, default: 4)
      settings.allowed_private_networks = parse_csv(env["HEDGEROW_ALLOWED_PRIVATE_NETWORKS"]?)
      settings.keep_read_days = parse_positive_int(env["HEDGEROW_KEEP_READ_DAYS"]?, default: 60)
      settings.keep_unread_days = parse_positive_int(env["HEDGEROW_KEEP_UNREAD_DAYS"]?, default: 180)
      settings.max_subscriptions = parse_positive_int(env["HEDGEROW_MAX_SUBSCRIPTIONS"]?, default: 1000)
      settings.default_time_zone = env["HEDGEROW_DEFAULT_TIME_ZONE"]?.try(&.strip).presence || "UTC"
      settings.contact_url = env["HEDGEROW_CONTACT_URL"]?.try(&.strip).presence
    end

    def self.configure_production!(config : Marten::Conf::GlobalSettings, env = ENV) : Nil
      secret_key = env["HEDGEROW_SECRET_KEY"]?.try(&.strip)
      if secret_key.nil? || secret_key.empty?
        raise Marten::Conf::Errors::InvalidConfiguration.new(
          "Missing required production environment variable: HEDGEROW_SECRET_KEY"
        )
      end

      allowed_hosts = parse_csv(env["HEDGEROW_ALLOWED_HOSTS"]?)
      if allowed_hosts.empty?
        raise Marten::Conf::Errors::InvalidConfiguration.new(
          "Missing required production environment variable: HEDGEROW_ALLOWED_HOSTS"
        )
      end

      config.debug = false
      config.host = "0.0.0.0"
      config.secret_key = secret_key
      config.allowed_hosts = allowed_hosts
      config.templates.cached = true
      config.assets.manifests = ["src/manifest.json"]
      unless config.middleware.includes?(Marten::Middleware::AssetServing)
        config.middleware = [Marten::Middleware::AssetServing] + config.middleware
      end

      config.database do |db|
        Hedgerow::DB::Dialect.configure_database(
          db,
          env["DATABASE_URL"]?.try(&.strip).presence || DEFAULT_PROD_DATABASE_URL,
          env["DATABASE_PASSWORD"]?
        )
      end
    end
  end

  def self.settings : Settings
    Marten.settings.hedgerow.as(Settings)
  end
end
