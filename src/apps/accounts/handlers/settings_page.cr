module Accounts
  # `/settings` (ADR-0013, 0014, 0026, 0029). The POST handlers re-render it with their schema's
  # errors and status 422, or redirect back with `?saved=1`.
  abstract class SettingsPage < Marten::Handler
    private def user : User
      Accounts.current_user(request).not_nil!
    end

    private def render_page(status = 200, **schemas)
      empty = Marten::Schema::DataHash.new
      zone = user.time_zone!
      context[:user] = user
      context[:time_zones] = TimeZones.all.includes?(zone) ? TimeZones.all : [zone] + TimeZones.all
      context[:local_time] = Time.utc.in(Time::Location.load(zone)).to_s("%H:%M")
      context[:saved] = request.query_params["saved"]? == "1"
      context[:last_admin] = user.last_admin?
      context[:theme_schema] = ThemeSchema.new(empty)
      context[:locale_schema] = LocaleSchema.new(empty)
      context[:time_zone_schema] = TimeZoneSchema.new(empty)
      context[:password_schema] = PasswordSchema.new(empty)
      context[:delete_schema] = DeleteAccountSchema.new(empty)
      schemas.each { |name, schema| context[name] = schema }
      render "accounts/settings.html", status: status
    end

    private def saved
      redirect("#{reverse("settings")}?saved=1")
    end
  end
end
