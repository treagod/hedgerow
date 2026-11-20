module Hedgerow
  module Template
    module Tag
      # `{% importmap %}`, replacing `MartenImportmap::Template::Tag::ImportMapTag` (ADR-0002, ADR-0017):
      # the importmap is the one inline script and carries the request's CSP nonce; the
      # `application` entrypoint loads via `src=` instead of a second inline `<script>`.
      # Hedgerow::App registers it and must stay after MartenImportmap::App in installed_apps.
      class ImportMapTag < Marten::Template::Tag::Base
        def initialize(parser : Marten::Template::Parser, source : String)
        end

        def render(context : Marten::Template::Context) : String
          request = context["request"]?.try(&.raw).as?(Marten::HTTP::Request)
          manager = ImportMap::Manager.instance
          json = manager.json(nil)
          entrypoint = JSON.parse(json)["imports"]["application"].as_s

          String.build do |io|
            io << %(<script type="importmap")
            io << %( nonce="#{HTML.escape(request.content_security_policy_nonce)}") if request
            io << '>' << json.gsub('<', "\\u003C") << "</script>\n"
            manager.preloads(nil).each do |url|
              io << %(<link rel="modulepreload" href="#{HTML.escape(url)}">\n)
            end
            io << %(<script type="module" src="#{HTML.escape(entrypoint)}"></script>\n)
          end
        end
      end
    end
  end
end
