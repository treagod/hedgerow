module Feeds
  class FolderNewHandler < Marten::Handlers::Schema
    include Accounts::SignedIn
    http_method_names :get, :post
    schema FolderSchema
    template_name "folders/new.html"

    def process_valid_schema
      folder, created = Folder.find_or_create(user, schema.name!)
      return redirect("/folders/#{folder.pk}") if folder && created

      schema.errors.add(:name, folder ? I18n.t("feeds.folders.taken") : I18n.t("feeds.folders.limit", max: MAX_FOLDERS))
      process_invalid_schema
    end
  end
end
