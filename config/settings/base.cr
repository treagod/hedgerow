Marten.configure do |config|
  # Development/test fallback; production.cr strictly requires HEDGEROW_SECRET_KEY.
  config.secret_key = "__insecure_hedgerow_development_only_key__"

  config.host = "127.0.0.1"
  config.port = ENV["PORT"]?.try(&.to_i?) || 8000

  config.assets.url = Hedgerow::Settings.normalize_assets_url(ENV["ASSETS_URL"]?)

  config.i18n.available_locales = ["en", "de"]
  config.i18n.default_locale = "en"
  config.i18n.fallbacks = ["en"]

  config.installed_apps = [
    MartenTurbo::App,
    MartenImportmap::App,
    MartenStimulus::App,
    MartenLucide::App,
    MartenAuth::App,
    Accounts::App,
    Feeds::App,
    Reader::App,
    Pwa::App,
    Hedgerow::App, # last: its {% importmap %} tag replaces MartenImportmap's
  ] of Marten::Apps::Config.class

  # Order matters. ClientIP first: Marten memoizes the scheme from X-Forwarded-Proto. Production
  # inserts AssetServing right after SecurityHeaders (Hedgerow::Settings.configure_production!).
  config.middleware = [
    Accounts::ClientIP::Middleware,
    Marten::Middleware::I18n,
    Hedgerow::SecurityHeaders,
    Marten::Middleware::Session,
    MartenAuth::Middleware,
    Accounts::LocaleMiddleware,
    Accounts::ThemeCookieMiddleware,
    Accounts::RequireSignIn,
    Hedgerow::Throttle,
  ] of Marten::Middleware.class

  config.templates.context_producers = [
    Marten::Template::ContextProducer::I18n,
    Marten::Template::ContextProducer::Request,
    Accounts::ThemeContextProducer,
  ]

  # Accounts and sessions (ADR-0004, ADR-0023). `Secure` is set by configure_https! (ADR-0024).
  config.auth.as(MartenAuth::Settings).user_model = Accounts::User
  config.sessions.store = :accounts
  config.sessions.cookie_name = "hedgerow_session"
  config.sessions.cookie_http_only = true
  config.sessions.cookie_same_site = "Lax"
  config.sessions.cookie_max_age = 30 * 24 * 3600
  config.csrf.cookie_http_only = true # Turbo reads the token from <meta name="csrf-token">
  config.request_max_body_size = 2 * 1024 * 1024

  # Rate limits (ADR-0017), applied by Hedgerow::Throttle: every matching rule counts.
  by_address = ->(r : Marten::HTTP::Request) { r.client_ip_address || "unknown" }
  by_user = ->(r : Marten::HTTP::Request) { "user:#{r.user_id}" }
  by_email = ->(r : Marten::HTTP::Request) { "email:#{r.data["email"]?.to_s.strip.downcase}" }
  throttle = config.throttle.as(MartenThrottle::Settings)
  # Weight the previous bucket so counters carry over when the current bucket rolls over.
  throttle.default_strategy = MartenThrottle::StrategyName::SlidingWindow
  throttle.draw do
    rule "sign_in_address", "/sign-in", limit: 5, per: 1.minute, methods: ["POST"], identifier: by_address
    rule "sign_in_email", "/sign-in", limit: 10, per: 15.minutes, methods: ["POST"], identifier: by_email
    rule "sign_up_address", "/sign-up", limit: 5, per: 10.minutes, methods: ["POST"], identifier: by_address
    {"password" => "/settings/password", "delete_account" => "/settings/delete-account"}.each do |name, path|
      rule "#{name}_user", path, limit: 5, per: 15.minutes, methods: ["POST"], identifier: by_user
      rule "#{name}_address", path, limit: 5, per: 15.minutes, methods: ["POST"], identifier: by_address
    end
    # Each can cause outbound requests (ADR-0017, ADR-0027).
    {"feed_new" => "/feeds/new", "opml_import" => "/opml/import"}.each do |name, path|
      rule "#{name}_user", path, limit: 30, per: 10.minutes, methods: ["POST"], identifier: by_user
      rule "#{name}_address", path, limit: 30, per: 10.minutes, methods: ["POST"], identifier: by_address
    end
    # "Load full text" fetches robots.txt and the page (ADR-0017).
    rule "full_text_user", %r{\A/entries/\d+/full-text\z}, limit: 30, per: 10.minutes, methods: ["POST"], identifier: by_user
    rule "full_text_address", %r{\A/entries/\d+/full-text\z}, limit: 30, per: 10.minutes, methods: ["POST"], identifier: by_address
    rule "image_user", "/img/*", limit: 600, per: 1.minute, methods: ["GET"], identifier: by_user
    rule "image_address", "/img/*", limit: 600, per: 1.minute, methods: ["GET"], identifier: by_address
  end

  lucide = config.lucide.as(MartenLucide::Settings)
  lucide.version = "1.37.0"
  lucide.sha256 = "d001ff465039224ad2936b5da7876d0549949bf81e648eb3cee50505f35822d8"

  importmap = config.importmap.as(MartenImportmap::Configuration)
  importmap.keep_cdn_urls = false
  importmap.vendor_scripts_dir = "src/assets/js/vendor/"

  Hedgerow::Settings.load_from_env(config.hedgerow.as(Hedgerow::Settings))
end
