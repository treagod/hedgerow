require "./feed_handler"
require "./mark_read"

module Reader
  # `POST /feeds/<id>/mark-read` (ADR-0028).
  class FeedMarkReadHandler < FeedHandler
    include MarkRead
    lookup_param :id # a class variable: subclasses do not inherit its value
  end
end
