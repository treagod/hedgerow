require "uri"

module Reader
  # The reader's content and its state line (ADR-0012), inside the `full_text_<id>` frame. One
  # place builds it for the page and for the frame's own answer (`/entries/<id>/full-text`).
  module FullText
    LABELS = {
      "none" => "feed", "ok" => "full", "pending" => "loading",
      "paywalled" => "paywalled", "failed" => "failed", "blocked" => "failed",
    }

    # *here* is the page the reader is on (where the forms and the no-JS reload go back to). *lazy*:
    # a pending entry's frame loads itself (the page); its own answer never does again. A pending
    # entry that failed for now and waits for its retry says so, without a frame or link that could
    # only answer the same (ADR-0007: 30 min × attempts). *feed_only* (the reader's own `never`):
    # the feed's content and "Load full text", whatever the shared entry holds.
    def self.build(entry : Feeds::Entry, here : String, lazy : Bool, feed_only : Bool = false, now : Time = Time.utc)
      id = entry.id!
      status = feed_only ? "none" : entry.extraction_status!
      waiting = status == "pending" && entry.extraction_attempts!.to_i > 0 && entry.extraction_locked_until!.to_utc > now
      loading = status == "pending" && !waiting
      url = entry.url.try { |u| u if u.matches?(%r{\Ahttps?://}i) }
      frame = "#{Marten.routes.reverse("entries:full_text", id: id)}?next=#{URI.encode_www_form(here)}"
      html, source = entry.reading_html(feed_only)
      {
        frame_id: "full_text_#{id}",
        state:    status,
        label:    "reader.full_text.#{waiting ? "waiting" : LABELS[status]? || "feed"}",
        blocked:  status == "blocked",
        src:      lazy && loading ? frame : nil,
        reload:   loading ? frame : nil,
        load:     url && status.in?("none", "failed") ? Marten.routes.reverse("entries:full_text", id: id) : nil,
        here:     here,
        url:      url,
        body:     {
          content: html.try { |content| ImageURL.rewrite(content) },
          summary: entry.summary_text.presence,
          source:  source,
        },
      }
    end
  end
end
