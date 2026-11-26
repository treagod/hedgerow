require "./settings_page"

module Accounts
  # Turns the reader's single-key shortcuts on or off (WCAG 2.1.4; owner, 2026-11-25).
  class ShortcutsHandler < Marten::Handlers::Schema
    include SettingsPage
    http_method_names :post
    schema ShortcutsSchema
    schema_context_name :shortcuts_schema

    def process_valid_schema
      User.filter(pk: user.pk).update(keyboard_shortcuts: schema.shortcuts == true, updated_at: Time.utc)
      super
    end
  end
end
