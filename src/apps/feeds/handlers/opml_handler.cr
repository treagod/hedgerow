module Feeds
  class OpmlHandler < Marten::Handlers::Schema
    include SidebarPage
    http_method_names :get
    schema OpmlSchema
    template_name "feeds/opml.html"
  end
end
