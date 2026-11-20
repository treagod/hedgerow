module Accounts
  class SignUpSchema < Marten::Schema
    field :email, :email
    field :password, :string, strip: false
    field :invite, :string, required: false

    validate :validate_account

    private def validate_account
      Accounts.check_password_rule(errors, :password, password)
      if (address = email) && User.filter(email: address.downcase).exists?
        errors.add(:email, I18n.t("accounts.sign_up.email_taken"))
      end
    end
  end
end
