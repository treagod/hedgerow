module Hedgerow
  # The one date helper (ADR-0014, ADR-0026): absolute dates in the user's zone and locale, relative
  # times without a zone. "Today" starts at midnight in the user's zone.
  module Dates
    # A card's time: "now", minutes or hours under a day, else the local date (with the year when it
    # is not this year's).
    def self.card(time : Time, zone : Time::Location, now : Time = Time.utc) : String
      age = now - time
      return I18n.t("hedgerow.time.now") if age < 1.minute
      return I18n.t("hedgerow.time.minutes", count: age.total_minutes.to_i) if age < 1.hour
      return I18n.t("hedgerow.time.hours", count: age.total_hours.to_i) if age < 1.day

      local = time.in(zone)
      I18n.l({local.year, local.month, local.day}, local.year == now.in(zone).year ? "short" : "long")
    end

    def self.absolute(time : Time, zone : Time::Location) : String
      I18n.l(time.in(zone), "long")
    end

    def self.start_of_today(zone : Time::Location, now : Time = Time.utc) : Time
      now.in(zone).at_beginning_of_day.to_utc
    end
  end
end
