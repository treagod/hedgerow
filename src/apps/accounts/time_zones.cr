module Accounts
  # IANA time zones from the system's tz database (ADR-0026).
  module TimeZones
    @@all : Array(String)?

    # `UTC` plus every zone in zone.tab (shipped by tzdata on Alpine and by macOS).
    def self.all : Array(String)
      @@all ||= begin
        path = File.join(ENV["TZDIR"]? || "/usr/share/zoneinfo", "zone.tab")
        names = File.exists?(path) ? File.read_lines(path).compact_map { |line| line.split('\t')[2]? unless line.starts_with?('#') } : [] of String
        (["UTC"] + names.sort).uniq
      end
    end

    def self.valid?(name : String?) : Bool
      return false if name.nil? || name.empty? || name == "Local"

      !Time::Location.load?(name).nil?
    rescue Time::Location::InvalidLocationNameError | Time::Location::InvalidTZDataError
      false
    end
  end
end
