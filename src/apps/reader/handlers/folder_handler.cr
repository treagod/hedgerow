require "./list_page"

module Reader
  # `/folders/<folder id>` and its entry URLs (ADR-0003); another user's id is a 404.
  class FolderHandler < Marten::Handlers::RecordDetail
    include ListPage
    model Feeds::Folder
    queryset user.folders
    lookup_param :id

    private getter scope : Scope { Scope.folder(user, record, show_all?) }
  end
end
