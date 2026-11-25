require "../hedgerow/record_id_parameter" # `<id:pk>`, registered before the maps are drawn

module Reader
  # `<scope:scope>`: one of the state and time lists of ADR-0003.
  class ScopeParameter < Marten::Routing::Parameter::Base
    def dumps(value) : Nil | ::String
      value.as?(::String).try { |kind| kind if Scope::STATES.includes?(kind) }
    end

    def loads(value : ::String) : ::String
      value
    end

    def regex : Regex
      /unread|starred|today|all/
    end
  end
end

Marten::Routing::Parameter.register "scope", Reader::ScopeParameter

module Reader
  # Mounted at `/<scope:scope>`: names `scopes:list`, `scopes:entry`.
  SCOPE_ROUTES = Marten::Routing::Map.draw do
    path "", ScopeHandler, name: "list"
    path "/entries/<entry_id:pk>", ScopeHandler, name: "entry"
  end
end
