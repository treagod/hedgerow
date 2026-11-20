require "./settings_page"

module Accounts
  # Deletes the signed-in user after a password check (ADR-0029); the last admin is refused.
  class DeleteAccountHandler < SettingsPage
    http_method_names :post

    def post
      schema = DeleteAccountSchema.new(request.data)
      return render_page(422, delete_schema: schema) if user.last_admin? # the page explains why

      if schema.valid? && !user.check_password(schema.password!)
        schema.errors.add(:password, I18n.t("accounts.settings.delete.wrong_password"))
      end
      return render_page(422, delete_schema: schema) unless schema.errors.empty? && DeleteUser.call(user)

      MartenAuth.sign_out(request)
      response = redirect(reverse("sign_in"))
      response.headers["Clear-Site-Data"] = %("cache", "storage")
      response
    end
  end
end
