module Accounts
  class TimeZoneSchema < Marten::Schema
    field :time_zone, :string, max_size: 64

    validate :validate_zone

    private def validate_zone
      return unless zone = time_zone

      errors.add(:time_zone, I18n.t("accounts.settings.time_zone.invalid")) unless TimeZones.valid?(zone)
    end
  end
end
