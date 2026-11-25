require "./settings_page"

module Accounts
  class TimeZoneHandler < Marten::Handlers::Schema
    include SettingsPage
    http_method_names :post
    schema TimeZoneSchema
    schema_context_name :time_zone_schema

    def process_valid_schema
      User.filter(pk: user.pk).update(time_zone: schema.time_zone!, updated_at: Time.utc)
      super
    end
  end
end
