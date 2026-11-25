module Feeds
  # Every subscription with its folder and title as an OPML download (ADR-0029).
  class OpmlExportHandler < Marten::Handler
    include Accounts::SignedIn
    http_method_names :get

    def get
      response = Marten::HTTP::Response.new(Opml.export(user), content_type: "application/xml; charset=utf-8")
      response.headers["Content-Disposition"] = %(attachment; filename="hedgerow.opml")
      response
    end
  end
end
