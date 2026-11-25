require "./settings_page"

module Accounts
  # The theme form of `/settings` and of the sidebar (ADR-0013). The sidebar's sends `next`, the page
  # it came from; only a path on this site is followed.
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

    def success_url : String
      path = request.data["next"]?.to_s
      local_path?(path) ? path : super
    end

    # "/unread", not "//host", "/\host" or "https://host" (browsers read a backslash as a slash).
    private def local_path?(path : String) : Bool
      path.starts_with?('/') && !path.starts_with?("//") && !path.matches?(/[\\\x00-\x1f\x7f]/)
    end
  end
end
