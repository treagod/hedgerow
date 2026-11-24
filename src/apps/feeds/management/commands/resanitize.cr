module Feeds
  # `bin/manage resanitize`: runs the stored content through the current sanitizer again, e.g. after
  # its allowlist changed (ADR-0010). Content it refuses is dropped.
  class Resanitize < Marten::CLI::Manage::Command::Base
    BATCH = 500

    def self.help : String
      "Run the stored feed content through the current sanitizer again."
    end

    def run
      changed = 0
      Entry.filter(content_html__isnull: false).each_batch(BATCH) do |entries|
        entries.each do |entry|
          html = entry.content_html!
          clean = begin
            Fetching::Sanitizer.clean(html, entry.url || entry.feed!.url!).presence
          rescue Fetching::Sanitizer::Refused
            nil
          end
          next if clean == html
          # Only the content read: a fetch that changed the entry meanwhile wins.
          changed += Entry.filter(pk: entry.pk, content_hash: entry.content_hash, content_html: html)
            .update(content_html: clean, updated_at: Time.utc)
        end
      end
      print("Rewrote the content of #{changed} entries.")
    end
  end
end
