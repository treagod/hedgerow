require "./list_page"

module Reader
  # `/unread`, `/starred`, `/today`, `/all` and their entry URLs (ADR-0003).
  class ScopeHandler < Marten::Handlers::Template
    include ListPage

    private getter scope : Scope { Scope.state(user, params["scope"].to_s) }
  end
end
