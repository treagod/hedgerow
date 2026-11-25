require "../../feeds/sidebar" # Feeds::SidebarPage: ./apps/** loads accounts before feeds

module Accounts
  class AdminUsersHandler < Marten::Handlers::RecordList
    include Feeds::SidebarPage
    http_method_names :get
    model User
    ordering :email # unique, so a total order
    page_size ADMIN_PAGE_SIZE
    list_context_name :users
    template_name "accounts/admin_users.html"

    before_render :add_page_context

    # Marten's paginator sends page 0 to the last page; ours sends it to the first.
    def paginate_queryset
      Accounts.admin_page(queryset, request)
    end

    private def add_page_context : Nil
      context[:user] = Accounts.current_user(request)
      context[:last_admin] = request.query_params["error"]? == "last_admin"
    end
  end
end
