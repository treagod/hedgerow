require "./settings_page"

module Accounts
  # Deletes the signed-in user after a password check (ADR-0029); the last admin is refused.
  class DeleteAccountHandler < SettingsPage
    http_method_names :post

    def post
      schema = DeleteAccountSchema.new(request.data)
      return render_page(422, delete_schema: schema) if user.last_admin? # the page explains why

      return render_page(422, delete_schema: schema) unless schema.valid?

      # DeleteUser re-checks the hash in its transaction: a password reset after this check wins.
      unless user.check_password(schema.password!) && DeleteUser.call(user, user.password)
        schema.errors.add(:password, I18n.t("accounts.settings.delete.wrong_password")) unless user.last_admin?
        return render_page(422, delete_schema: schema)
      end

      MartenAuth.sign_out(request)
      response = redirect(reverse("sign_in"))
      response.headers["Clear-Site-Data"] = %("cache", "storage")
      response
    end
  end
end
