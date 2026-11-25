module Feeds
  # Deletes the folder; its subscriptions stay, without a folder.
  class FolderDeleteHandler < Marten::Handlers::RecordDelete
    include Accounts::SignedIn
    http_method_names :post
    model Folder
    queryset user.folders
    lookup_param :id
    success_url "/"
  end
end
