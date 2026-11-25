module Feeds
  # The `sidebar` frame alone, reloaded after a frame navigation (ADR-0003). `path` is the page the
  # frame sits on: it marks the current list and is where the theme form returns to.
  class SidebarHandler < Marten::Handlers::Template
    include Accounts::SignedIn
    http_method_names :get
    template_name "feeds/_sidebar.html"

    before_render :add_sidebar

    private def add_sidebar : Nil
      context[:sidebar] = Sidebar.build(user, user.subscriptions.join(:feed).to_a, request.query_params["path"]?)
    end
  end
end
