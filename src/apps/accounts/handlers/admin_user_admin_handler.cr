module Accounts
  # Makes a user an admin or removes the role; the last admin keeps it (ADR-0004).
  class AdminUserAdminHandler < Marten::Handler
    http_method_names :post

    def post
      target = User.get(pk: params["id"].to_s.to_i64) || raise Marten::HTTP::Errors::NotFound.new("Not found")
      value = request.data["admin"]?
      unless value == "true" || value == "false"
        return respond(I18n.t("accounts.admin.users.invalid_role"), content_type: "text/plain", status: 422)
      end

      admin = value == "true"
      users = User.filter(pk: target.pk)
      if admin
        users.update(admin: true, updated_at: Time.utc)
      elsif !target.without_removing_last_admin { users.update(admin: false, updated_at: Time.utc) }
        return redirect("#{reverse("admin_users")}?error=last_admin")
      end
      return redirect(reverse("settings")) if !admin && target.pk == Accounts.current_user(request).try(&.pk)

      redirect(reverse("admin_users"))
    end
  end
end
