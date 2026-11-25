require "../spec_helper"

describe Hedgerow::Dates do
  it "starts Today at local midnight, also on the days the clocks change" do
    auckland = Time::Location.load("Pacific/Auckland")
    los_angeles = Time::Location.load("America/Los_Angeles")
    # {now, Auckland's midnight, Los Angeles' midnight}, worked out by hand.
    {
      {Time.utc(2026, 11, 25, 12), Time.utc(2026, 11, 25, 11), Time.utc(2026, 11, 25, 8)},
      # Los Angeles springs forward at 10:00 UTC: its midnight was still PST (UTC-8).
      {Time.utc(2026, 3, 8, 10), Time.utc(2026, 3, 7, 11), Time.utc(2026, 3, 8, 8)},
      # Los Angeles falls back at 09:00 UTC: its midnight was still PDT (UTC-7).
      {Time.utc(2026, 11, 1, 20), Time.utc(2026, 11, 1, 11), Time.utc(2026, 11, 1, 7)},
      # Auckland falls back at 14:00 UTC on 4 April: its midnight of 5 April was still NZDT (UTC+13).
      {Time.utc(2026, 4, 5), Time.utc(2026, 4, 4, 11), Time.utc(2026, 4, 4, 7)},
      # Auckland springs forward at 14:00 UTC on 26 September: its midnight of 27 September was NZST (UTC+12).
      {Time.utc(2026, 9, 27), Time.utc(2026, 9, 26, 12), Time.utc(2026, 9, 26, 7)},
    }.each do |(now, in_auckland, in_los_angeles)|
      Hedgerow::Dates.start_of_today(auckland, now).should eq in_auckland
      Hedgerow::Dates.start_of_today(los_angeles, now).should eq in_los_angeles
    end
  end

  it "writes a card's time relative under a day, else as the date in the user's zone, in English and German" do
    zone = Time::Location.load("Pacific/Auckland")
    now = Time.utc(2026, 11, 25, 12) # 26 Nov 01:00 in Auckland
    times = [now - 30.seconds, now - 1.minute, now - 59.minutes, now - 1.hour, now - 23.hours - 59.minutes,
             now - 1.day, Time.utc(2025, 11, 30, 12)]
    {
      "en" => ["now", "1 min", "59 min", "1 h", "23 h", "Nov 25", "December 01, 2025"],
      "de" => ["jetzt", "1 Min.", "59 Min.", "1 Std.", "23 Std.", "25.11.", "01. Dezember 2025"],
    }.each do |locale, texts|
      I18n.with_locale(locale) do
        times.map { |time| Hedgerow::Dates.card(time, zone, now) }.should eq texts
      end
    end
  end
end
