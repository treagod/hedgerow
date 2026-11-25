require "./settings_page"

module Accounts
  # Changing the password ends every other session and gives this one a new key (ADR-0017, 0023).
  class PasswordHandler < Marten::Handlers::Schema
    include SettingsPage
    http_method_names :post
    schema PasswordSchema
    schema_context_name :password_schema

    def process_valid_schema
      unless user.check_password(schema.current_password!) && user.replace_password(schema.new_password!)
        schema.errors.add(:current_password, I18n.t("accounts.settings.password.wrong"))
        return process_invalid_schema
      end
      MartenAuth.update_session_auth_hash(request, user)
      super
    end
  end
end
