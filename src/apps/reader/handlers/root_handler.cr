module Reader
  # `/` opens the unread list (ADR-0003).
  class RootHandler < Marten::Handlers::Redirect
    http_method_names :get

    def redirect_url
      reverse("scopes:list", scope: "unread")
    end
  end
end
