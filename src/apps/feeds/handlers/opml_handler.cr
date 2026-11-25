module Feeds
  class OpmlHandler < Marten::Handlers::Schema
    http_method_names :get
    schema OpmlSchema
    template_name "feeds/opml.html"
  end
end
