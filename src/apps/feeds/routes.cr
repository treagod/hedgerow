require "../hedgerow/record_id_parameter" # `<id:pk>`, registered before the maps are drawn

module Feeds
  FEED_ROUTES = Marten::Routing::Map.draw do
    path "/new", FeedNewHandler, name: "new"
    path "/<id:pk>", Reader::FeedHandler, name: "show"
    path "/<id:pk>/entries/<entry_id:pk>", Reader::FeedHandler, name: "entry"
    path "/<id:pk>/edit", FeedEditHandler, name: "edit"
    path "/<id:pk>/refresh", FeedRefreshHandler, name: "refresh"
    path "/<id:pk>/unsubscribe", FeedUnsubscribeHandler, name: "unsubscribe"
    path "/<id:pk>/mark-read", Reader::FeedMarkReadHandler, name: "mark_read"
  end

  FOLDER_ROUTES = Marten::Routing::Map.draw do
    path "/new", FolderNewHandler, name: "new"
    path "/<id:pk>", Reader::FolderHandler, name: "show"
    path "/<id:pk>/entries/<entry_id:pk>", Reader::FolderHandler, name: "entry"
    path "/<id:pk>/edit", FolderEditHandler, name: "edit"
    path "/<id:pk>/delete", FolderDeleteHandler, name: "delete"
    path "/<id:pk>/mark-read", Reader::FolderMarkReadHandler, name: "mark_read"
    path "/<id:pk>/toggle", FolderToggleHandler, name: "toggle"
  end

  OPML_ROUTES = Marten::Routing::Map.draw do
    path "", OpmlHandler, name: "index"
    path "/import", OpmlImportHandler, name: "import"
    path "/export", OpmlExportHandler, name: "export"
  end
end
