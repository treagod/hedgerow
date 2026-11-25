require "./settings_page"

module Accounts
  class ThemeHandler < Marten::Handlers::Schema
    include SettingsPage
    http_method_names :post
    schema ThemeSchema
    schema_context_name :theme_schema

    def process_valid_schema
      User.filter(pk: user.pk).update(theme: schema.theme!, updated_at: Time.utc)
      user.theme = schema.theme!
      super
    end
  end
end
