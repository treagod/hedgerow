module Feeds
  # `bin/manage resanitize`: runs the stored content and extracted full text through the current sanitizer again, e.g. after
  # its allowlist changed (ADR-0010). Content it refuses is dropped.
  class Resanitize < Marten::CLI::Manage::Command::Base
    BATCH = 500

    def self.help : String
      "Run the stored feed content and full text through the current sanitizer again."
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
      extracted = 0
      Entry.filter(extracted_html__isnull: false).each_batch(BATCH) do |entries|
        entries.each do |entry|
          html = entry.extracted_html!
          base = entry.url || entry.feed!.url!
          clean = begin
            Fetching::Sanitizer.clean(html, base).presence
          rescue Fetching::Sanitizer::Refused
            nil
          end
          next if clean == html
          # Only the text read: an extraction that replaced it meanwhile wins, and a status changed
          # meanwhile (pending again) stays. Refused text is no full text any more (ADR-0010).
          rewritten = Entry.filter(pk: entry.pk, extracted_html: html).update(extracted_html: clean)
          Entry.filter(pk: entry.pk, extraction_status: "ok", extracted_html__isnull: true).update(extraction_status: "failed") unless clean
          extracted += rewritten
        end
      end
      print("Rewrote the content of #{changed} entries and the full text of #{extracted}.")
    end
  end
end
