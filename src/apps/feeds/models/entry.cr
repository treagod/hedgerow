module Feeds
  # One item of a feed, shared by every subscriber; content is stored sanitized (ADR-0006, ADR-0010).
  class Entry < Marten::Model
    db_table :entries

    field :id, :big_int, primary_key: true, auto: true
    field :feed, :many_to_one, to: Feeds::Feed, related: :entries, on_delete: :cascade
    field :guid, :string, max_size: 512
    field :url, :string, max_size: 2048, null: true, blank: true
    field :title, :string, max_size: 1000, blank: true
    field :author, :string, max_size: 255, null: true, blank: true
    field :content_html, :text, null: true, blank: true
    field :summary_text, :string, max_size: 400, blank: true
    field :image_url, :string, max_size: 2048, null: true, blank: true
    field :content_hash, :string, max_size: 64
    field :published_at, :date_time, index: true
    field :last_seen_at, :date_time
    # Full text (Stage 2, ADR-0012); written only by Extraction::Pipeline, Feeds::Ingest and the
    # "Load full text" handler. The claim and the retry time share `extraction_locked_until` (ADR-0007).
    field :extracted_html, :text, null: true, blank: true
    field :extraction_status, :string, max_size: 16, default: "none"
    field :extraction_locked_until, :date_time, default: Feeds::Feed::EPOCH
    field :extraction_attempts, :int, default: 0
    field :extracted_at, :date_time, null: true, blank: true
    field :created_at, :date_time, auto_now_add: true
    field :updated_at, :date_time, auto_now: true

    db_unique_constraint :entries_feed_guid_uniq, field_names: [:feed, :guid]
    db_index :entries_extraction_idx, field_names: [:extraction_status, :extraction_locked_until, :id] # the worker's order, without a sort

    STATUSES = %w(none pending ok failed paywalled blocked)

    before_validation :set_defaults

    # What a reader reads (ADR-0012) and where it comes from (`full` or `feed`, ADR-0021's
    # `reading_source`): the stored full text while it is shown (`ok`, or `pending` until a new one
    # replaces it), else the feed's own content. *feed_only*: the reader's subscription says `never`
    # and they did not ask for the full text. The reader, offline reading and AI features share it.
    def reading_html(feed_only : Bool = false) : {String?, String}
      if !feed_only && extraction_status.in?("ok", "pending") && (text = extracted_html.presence)
        {text, "full"}
      else
        {content_html.presence, "feed"}
      end
    end

    private def set_defaults
      self.extraction_locked_until ||= Feeds::Feed::EPOCH
    end
  end
end
