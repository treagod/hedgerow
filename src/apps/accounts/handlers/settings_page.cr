require "../../feeds/sidebar" # Feeds::SidebarPage: ./apps/** loads accounts before feeds

module Accounts
  # `/settings` (ADR-0013, 0014, 0026, 0029). Each form posts to a Schema handler that re-renders
  # the page with its errors and status 422, or redirects back with `?saved=1`.
  module SettingsPage
    include SignedIn

    macro included
      include Feeds::SidebarPage
      template_name "accounts/settings.html"
      before_render :add_settings_context
    end

    def success_url : String
      "#{reverse("settings:index")}?saved=1"
    end

    private def add_settings_context : Nil
      zone = user.time_zone!
      context[:user] = user
      context[:time_zones] = TimeZones.all.includes?(zone) ? TimeZones.all : [zone] + TimeZones.all
      context[:local_time] = Time.utc.in(Time::Location.load(zone)).to_s("%H:%M")
      context[:saved] = request.query_params["saved"]? == "1"
      context[:last_admin] = user.last_admin?
      empty = Marten::Schema::DataHash.new
      {theme_schema: ThemeSchema, locale_schema: LocaleSchema, time_zone_schema: TimeZoneSchema,
       shortcuts_schema: ShortcutsSchema, password_schema: PasswordSchema, delete_schema: DeleteAccountSchema}.each do |name, schema|
        context[name] = schema.new(empty) unless context.has_key?(name) # the posted one, with its errors
      end
    end
  end
end
