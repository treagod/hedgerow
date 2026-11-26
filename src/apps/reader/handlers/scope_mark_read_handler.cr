require "./scope_handler"
require "./mark_read"

module Reader
  # `POST /<scope>/mark-read` (ADR-0028).
  class ScopeMarkReadHandler < ScopeHandler
    include MarkRead
  end
end
