require "json"

module Pwa
  # The web app manifest (ADR-0021). Its colours are the canvas of the viewer's theme; the page
  # links it with `crossorigin="use-credentials"`, so the user's theme or the theme cookie applies.
  class ManifestHandler < Marten::Handler
    http_method_names :get

    CANVAS = {"light" => "#F7F6F1", "dark" => "#101B16"}

    def get
      theme = Accounts.current_user(request).try(&.theme) || request.cookies[Accounts::THEME_COOKIE]?
      canvas = CANVAS[theme]? || CANVAS["light"]
      icons = [
        {src: Marten.assets.url("icons/icon-192.png"), sizes: "192x192", type: "image/png"},
        {src: Marten.assets.url("icons/icon-512.png"), sizes: "512x512", type: "image/png"},
        {src: Marten.assets.url("icons/icon-maskable-192.png"), sizes: "192x192", type: "image/png", purpose: "maskable"},
        {src: Marten.assets.url("icons/icon-maskable-512.png"), sizes: "512x512", type: "image/png", purpose: "maskable"},
      ]
      manifest = {
        name:             I18n.t("pwa.manifest.name"),
        short_name:       I18n.t("pwa.manifest.name"),
        lang:             I18n.locale,
        start_url:        "/unread",
        scope:            "/",
        display:          "standalone",
        theme_color:      canvas,
        background_color: canvas,
        icons:            icons,
      }
      response = respond manifest.to_json, content_type: "application/manifest+json"
      # Personal (the theme can change under the same cookie): never reused from a cache.
      response.headers["Cache-Control"] = "private, no-store"
      response
    end
  end
end
