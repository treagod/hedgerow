module Accounts
  class DeleteAccountSchema < Marten::Schema
    field :password, :string, strip: false
  end
end
