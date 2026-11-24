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
    field :created_at, :date_time, auto_now_add: true
    field :updated_at, :date_time, auto_now: true

    db_unique_constraint :entries_feed_guid_uniq, field_names: [:feed, :guid]
  end
end
