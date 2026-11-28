require "./settings_page"

module Accounts
  # The theme form of `/settings` and of the sidebar (ADR-0013). The sidebar's sends `next`, the page
  # it came from; only a path on this site is followed.
  class ThemeHandler < Marten::Handlers::Schema
    include SettingsPage
    include Hedgerow::RedirectBack
    http_method_names :post
    schema ThemeSchema
    schema_context_name :theme_schema

    def process_valid_schema
      user.update_columns(theme: schema.theme!, updated_at: Time.utc)
      super
    end

    def success_url : String
      back_or(super)
    end
  end
end
