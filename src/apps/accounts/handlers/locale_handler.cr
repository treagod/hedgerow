require "./settings_page"

module Accounts
  class LocaleHandler < SettingsPage
    http_method_names :post

    def post
      schema = LocaleSchema.new(request.data)
      return render_page(422, locale_schema: schema) unless schema.valid?

      User.filter(pk: user.pk).update(locale: schema.locale.presence, updated_at: Time.utc)
      saved
    end
  end
end
