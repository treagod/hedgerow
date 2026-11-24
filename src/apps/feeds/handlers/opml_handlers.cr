require "./page"

module Feeds
  class OpmlHandler < Page
    http_method_names :get

    def get
      render "feeds/opml.html", context: {schema: OpmlSchema.new(Marten::Schema::DataHash.new), report: false}
    end
  end

  # Imports an uploaded OPML file (at most 2 MB, the request body limit) and shows what it did.
  class OpmlImportHandler < Page
    http_method_names :post

    def post
      schema = OpmlSchema.new(request.data)
      if schema.valid?
        report = Opml.import(user, schema.file!.io.getb_to_end)
        return render "feeds/opml.html", context: {schema: schema, report: true, imported: report.imported,
                                                   skipped: report.skipped, skipped_folders: report.skipped_folders.join(", ")}
      end
      render "feeds/opml.html", context: {schema: schema, report: false}, status: 422
    rescue error : Opml::Error
      schema = OpmlSchema.new(Marten::Schema::DataHash.new)
      render "feeds/opml.html", context: {schema: schema, report: false, error: error.message}, status: 422
    end
  end

  # Every subscription with its folder and title as an OPML download (ADR-0029).
  class OpmlExportHandler < Page
    http_method_names :get

    def get
      response = Marten::HTTP::Response.new(Opml.export(user), content_type: "application/xml; charset=utf-8")
      response.headers["Content-Disposition"] = %(attachment; filename="hedgerow.opml")
      response
    end
  end
end
