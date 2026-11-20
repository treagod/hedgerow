module Accounts
  # Password reset without e-mail; ends all of the user's sessions (ADR-0004, ADR-0023).
  class SetPassword < Marten::CLI::Manage::Command::Base
    include PasswordPrompt

    def self.help : String
      I18n.t("accounts.management.set_password_help")
    end

    @email : String = ""

    def setup
      on_argument(:email, I18n.t("accounts.management.user_email")) { |v| @email = v }
    end

    def run
      user = User.get(email: @email.strip.downcase)
      print_error_and_exit(I18n.t("accounts.management.user_missing")) if user.nil?
      unless user.replace_password(read_new_password(false))
        print_error_and_exit(I18n.t("accounts.management.password_changed"))
      end
      print(I18n.t("accounts.management.password_set", email: user.email))
    end
  end
end
