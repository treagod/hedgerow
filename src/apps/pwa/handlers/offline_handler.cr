module Pwa
  # What the service worker shows for a page it cannot load and has no copy of (ADR-0021).
  class OfflineHandler < Marten::Handlers::Template
    http_method_names :get
    template_name "pwa/offline.html"
  end
end
