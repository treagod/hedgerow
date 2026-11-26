require "./folder_handler"
require "./mark_read"

module Reader
  # `POST /folders/<id>/mark-read` (ADR-0028).
  class FolderMarkReadHandler < FolderHandler
    include MarkRead
    lookup_param :id # a class variable: subclasses do not inherit its value
  end
end
