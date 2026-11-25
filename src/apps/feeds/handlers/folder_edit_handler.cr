module Feeds
  class FolderEditHandler < Marten::Handlers::RecordUpdate
    include SidebarPage
    http_method_names :get, :post
    model Folder
    queryset user.folders
    lookup_param :id
    schema FolderSchema
    template_name "folders/edit.html"
    record_context_name :folder

    before_render :add_form_context

    def process_valid_schema
      if user.folders.filter(name: schema.name!).exclude(pk: record.pk).exists?
        schema.errors.add(:name, I18n.t("feeds.folders.taken"))
        return process_invalid_schema
      end
      super
    end

    def save_record : Nil
      user.folders.filter(pk: record.pk).update(name: schema.name!, updated_at: Time.utc)
    end

    # From the dialog back to the list, which shows the new name; the page stays with a notice.
    def success_url
      modal? ? reverse("folders:show", id: record.pk) : "#{reverse("folders:edit", id: record.pk)}?saved=1"
    end

    private def add_form_context : Nil
      context[:name] = schema.name || record.name
      context[:saved] = request.query_params["saved"]?
    end
  end
end
