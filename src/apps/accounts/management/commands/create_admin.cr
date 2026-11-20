module Accounts
  # The only way to create the first admin (ADR-0004).
  class CreateAdmin < Marten::CLI::Manage::Command::Base
    include PasswordPrompt

    def self.help : String
      I18n.t("accounts.management.create_admin_help")
    end

    @email : String = ""
    @password_stdin = false

    def setup
      on_argument(:email, I18n.t("accounts.management.admin_email")) { |v| @email = v }
      on_option("password-stdin", I18n.t("accounts.management.password_stdin")) { @password_stdin = true }
    end

    def run
      print_error_and_exit(I18n.t("accounts.management.create_admin_usage")) if @email.blank?
      if User.filter(email: @email.strip.downcase).exists?
        print_error_and_exit(I18n.t("accounts.sign_up.email_taken"))
      end

      user = User.new(email: @email, admin: true)
      user.set_password(read_new_password(@password_stdin))
      print_error_and_exit(user.errors.map(&.message).join("\n")) unless user.save
      print(I18n.t("accounts.management.admin_created", email: user.email))
    end
  end
end
