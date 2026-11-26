module Accounts
  # A checkbox: unchecked sends nothing, which means off.
  class ShortcutsSchema < Marten::Schema
    field :shortcuts, :bool, required: false
  end
end
