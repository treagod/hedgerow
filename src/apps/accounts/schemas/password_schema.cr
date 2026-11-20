module Accounts
  class PasswordSchema < Marten::Schema
    field :current_password, :string, strip: false
    field :new_password, :string, strip: false

    validate :validate_new_password

    private def validate_new_password
      Accounts.check_password_rule(errors, :new_password, new_password)
    end
  end
end
