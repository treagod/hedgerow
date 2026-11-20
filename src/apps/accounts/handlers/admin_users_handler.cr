module Accounts
  class AdminUsersHandler < Marten::Handler
    http_method_names :get

    def get
      render "accounts/admin_users.html", context: {
        user:       Accounts.current_user(request),
        users:      User.all.order(:email),
        last_admin: request.query_params["error"]? == "last_admin",
      }
    end
  end
end
