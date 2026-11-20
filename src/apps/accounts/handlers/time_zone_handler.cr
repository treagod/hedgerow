require "./settings_page"

module Accounts
  class TimeZoneHandler < SettingsPage
    http_method_names :post

    def post
      schema = TimeZoneSchema.new(request.data)
      return render_page(422, time_zone_schema: schema) unless schema.valid?

      User.filter(pk: user.pk).update(time_zone: schema.time_zone!, updated_at: Time.utc)
      saved
    end
  end
end
