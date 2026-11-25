module Feeds
  # Deletes the folder; its subscriptions stay, without a folder. GET is the confirmation (a dialog).
  class FolderDeleteHandler < Marten::Handlers::RecordDelete
    include SidebarPage
    http_method_names :get, :post
    model Folder
    queryset user.folders
    lookup_param :id
    template_name "folders/delete.html"
    record_context_name :folder
    success_url "/"
  end
end
