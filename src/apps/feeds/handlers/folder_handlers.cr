require "./page"

module Feeds
  class FolderNewHandler < Page
    http_method_names :get, :post

    def get
      render "folders/new.html", context: {schema: FolderSchema.new(Marten::Schema::DataHash.new)}
    end

    def post
      schema = FolderSchema.new(request.data)
      if schema.valid?
        folder, created = Folder.find_or_create(user, schema.name!.strip)
        return redirect("/folders/#{folder.pk}") if folder && created

        schema.errors.add(:name, folder ? I18n.t("feeds.folders.taken") : I18n.t("feeds.folders.limit", max: MAX_FOLDERS))
      end
      render "folders/new.html", context: {schema: schema}, status: 422
    end
  end

  class FolderEditHandler < Page
    http_method_names :get, :post

    def get
      render_page(FolderSchema.new(Marten::Schema::DataHash.new))
    end

    def post
      schema = FolderSchema.new(request.data)
      if schema.valid?
        name = schema.name!.strip
        if user.folders.filter(name: name).exclude(pk: folder.pk).exists?
          schema.errors.add(:name, I18n.t("feeds.folders.taken"))
        else
          user.folders.filter(pk: folder.pk).update(name: name, updated_at: Time.utc)
          return redirect("#{reverse("folder_edit", id: folder.pk)}?saved=1")
        end
      end
      render_page(schema, 422)
    end

    private def render_page(schema, status = 200)
      render "folders/edit.html", context: {schema: schema, folder: folder, name: schema.name || folder.name,
                                            saved: request.query_params["saved"]?}, status: status
    end
  end

  # Deletes the folder; its subscriptions stay, without a folder.
  class FolderDeleteHandler < Page
    http_method_names :post

    def post
      folder.delete
      redirect("/")
    end
  end
end
