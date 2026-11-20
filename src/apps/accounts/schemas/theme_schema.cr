module Accounts
  class ThemeSchema < Marten::Schema
    field :theme, :string, choices: THEMES
  end
end
