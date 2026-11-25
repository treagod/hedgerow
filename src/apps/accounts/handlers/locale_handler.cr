require "./settings_page"

module Accounts
  class LocaleHandler < Marten::Handlers::Schema
    include SettingsPage
    http_method_names :post
    schema LocaleSchema
    schema_context_name :locale_schema

    def process_valid_schema
      User.filter(pk: user.pk).update(locale: schema.locale.presence, updated_at: Time.utc)
      super
    end
  end
end
