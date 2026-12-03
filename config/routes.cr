Marten.routes.draw do
  path "/", Reader::RootHandler, name: "root"
  path "/health", Hedgerow::HealthHandler, name: "health"

  path "/sign-in", Accounts::SignInHandler, name: "sign_in"
  path "/sign-up", Accounts::SignUpHandler, name: "sign_up"
  path "/sign-out", Accounts::SignOutHandler, name: "sign_out"
  path "/settings", Accounts::SETTINGS_ROUTES, name: "settings"
  path "/admin", Accounts::ADMIN_ROUTES, name: "admin"

  # The installable app (ADR-0021); public, like /health.
  path "/manifest.webmanifest", Pwa::ManifestHandler, name: "manifest"
  path "/sw.js", Pwa::ServiceWorkerHandler, name: "service_worker"
  path "/offline", Pwa::OfflineHandler, name: "offline"

  path "/img/<sig:str>/<b64:str>", Reader::ImageProxyHandler, name: "image_proxy"

  path "/sidebar", Feeds::SidebarHandler, name: "sidebar"
  path "/<scope:scope>", Reader::SCOPE_ROUTES, name: "scopes" # unread, starred, today, all
  path "/entries", Reader::ENTRY_ROUTES, name: "entries"
  path "/feeds", Feeds::FEED_ROUTES, name: "feeds"
  path "/folders", Feeds::FOLDER_ROUTES, name: "folders"
  path "/opml", Feeds::OPML_ROUTES, name: "opml"

  if (Marten.env.development? || Marten.env.test?) && Marten.settings.assets.url.starts_with?("/")
    path "#{Marten.settings.assets.url}<path:path>", Marten::Handlers::Defaults::Development::ServeAsset, name: "assets"
  end
end
