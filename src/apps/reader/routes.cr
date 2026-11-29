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

module Reader
  # `<change:entry_change>`: the four state changes of `/entries/<id>/…` (ADR-0003). A closed list, so
  # later `/entries/<id>/…` routes do not collide with it.
  class EntryChangeParameter < Marten::Routing::Parameter::Base
    def dumps(value) : Nil | ::String
      value.as?(::String).try { |change| change if EntryChangeHandler::CHANGES.includes?(change) }
    end

    def loads(value : ::String) : ::String
      value
    end

    def regex : Regex
      /star|unstar|read|unread/
    end
  end
end

Marten::Routing::Parameter.register "scope", Reader::ScopeParameter
Marten::Routing::Parameter.register "entry_change", Reader::EntryChangeParameter

module Reader
  # Mounted at `/<scope:scope>`: names `scopes:list`, `scopes:entry`.
  SCOPE_ROUTES = Marten::Routing::Map.draw do
    path "", ScopeHandler, name: "list"
    path "/entries/<entry_id:pk>", ScopeHandler, name: "entry"
    path "/mark-read", ScopeMarkReadHandler, name: "mark_read"
  end

  # Mounted at `/entries`: `entries:change` (star, unstar, read, unread; `<id>` is the entry's id) and
  # `entries:full_text` (ADR-0012).
  ENTRY_ROUTES = Marten::Routing::Map.draw do
    path "/<id:pk>/full-text", FullTextHandler, name: "full_text"
    path "/<id:pk>/<change:entry_change>", EntryChangeHandler, name: "change"
  end
end
