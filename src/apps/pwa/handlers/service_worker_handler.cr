module Pwa
  # `/sw.js` (ADR-0021): the script in src/apps/pwa/sw.js, after a line with its settings.
  class ServiceWorkerHandler < Marten::Handler
    http_method_names :get

    SCRIPT = {{ read_file("#{__DIR__}/../sw.js") }}

    # What /offline needs to look right offline; every other asset is cached on first use.
    PRECACHE = %w(css/tokens.css css/layout.css css/components.css css/reader.css
      fonts/inter/InterVariable.woff2 fonts/fraunces/Fraunces-Variable.woff2 illustrations/brand-leaf.svg)

    def get
      config = {
        version:  Pwa.cache_version,
        assets:   Marten.settings.assets.url,
        offline:  reverse("offline"),
        precache: PRECACHE.map { |path| Marten.assets.url(path) },
      }
      response = respond "const CONFIG = #{config.to_json}\n#{SCRIPT}", content_type: "text/javascript; charset=utf-8"
      response.headers["Cache-Control"] = "no-cache"
      response
    end
  end
end
