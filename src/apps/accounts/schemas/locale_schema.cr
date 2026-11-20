module Accounts
  class LocaleSchema < Marten::Schema
    # "" is the browser's language; Marten checks choices even for an empty optional field.
    field :locale, :string, required: false, choices: [""] + LOCALES
  end
end
