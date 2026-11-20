module Accounts
  class SignInSchema < Marten::Schema
    field :email, :string, max_size: 254
    field :password, :string, strip: false
  end
end
