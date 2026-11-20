require "./settings_page"

module Accounts
  class ThemeHandler < SettingsPage
    http_method_names :post

    def post
      schema = ThemeSchema.new(request.data)
      return render_page(422, theme_schema: schema) unless schema.valid?

      User.filter(pk: user.pk).update(theme: schema.theme!, updated_at: Time.utc)
      user.theme = schema.theme!
      saved
    end
  end
end
