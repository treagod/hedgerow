module Accounts
  # The admin's "delete user" (ADR-0004, 0029). Admins delete their own account under /settings.
  class AdminUserDeleteHandler < Marten::Handler
    http_method_names :post

    def post
      target = User.get(pk: params["id"].to_s.to_i64)
      if target.nil? || target.pk == Accounts.current_user(request).try(&.pk)
        raise Marten::HTTP::Errors::NotFound.new("Not found")
      end
      return redirect("#{reverse("admin_users")}?error=last_admin") unless DeleteUser.call(target)

      redirect(reverse("admin_users"))
    end
  end
end
