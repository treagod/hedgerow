module Feeds
  # Imports an uploaded OPML file (at most 2 MB, the request body limit) and shows what it did.
  class OpmlImportHandler < Marten::Handlers::Schema
    include Accounts::SignedIn
    http_method_names :post
    schema OpmlSchema
    template_name "feeds/opml.html"

    def process_valid_schema
      report = Opml.import(user, schema.file!.io.getb_to_end)
      render_to_response({report: true, imported: report.imported, skipped: report.skipped,
                          skipped_folders: report.skipped_folders.join(", ")})
    rescue error : Opml::Error
      render_to_response({error: error.message}, status: 422)
    end
  end
end
