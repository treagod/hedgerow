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
    Hedgerow::App,
  ] of Marten::Apps::Config.class

  config.middleware = [
    Marten::Middleware::I18n,
  ] of Marten::Middleware.class

  config.templates.context_producers = [
    Marten::Template::ContextProducer::I18n,
    Marten::Template::ContextProducer::Request,
  ]

  lucide = config.lucide.as(MartenLucide::Settings)
  lucide.version = "1.37.0"
  lucide.sha256 = "d001ff465039224ad2936b5da7876d0549949bf81e648eb3cee50505f35822d8"

  importmap = config.importmap.as(MartenImportmap::Configuration)
  importmap.keep_cdn_urls = false
  importmap.vendor_scripts_dir = "src/assets/js/vendor/"

  Hedgerow::Settings.load_from_env(config.hedgerow.as(Hedgerow::Settings))
end
