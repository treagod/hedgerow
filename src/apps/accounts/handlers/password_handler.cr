require "./settings_page"

module Accounts
  # Changing the password ends every other session and gives this one a new key (ADR-0017, 0023).
  class PasswordHandler < SettingsPage
    http_method_names :post

    def post
      schema = PasswordSchema.new(request.data)
      if schema.valid? && !user.check_password(schema.current_password!)
        schema.errors.add(:current_password, I18n.t("accounts.settings.password.wrong"))
      end
      return render_page(422, password_schema: schema) unless schema.errors.empty?

      unless user.replace_password(schema.new_password!)
        schema.errors.add(:current_password, I18n.t("accounts.settings.password.wrong"))
        return render_page(422, password_schema: schema)
      end
      MartenAuth.update_session_auth_hash(request, user)
      saved
    end
  end
end
