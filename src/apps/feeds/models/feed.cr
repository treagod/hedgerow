module Feeds
  # One row per normalized feed URL, shared by every subscriber (ADR-0006, ADR-0027). The schedule
  # of the worker lives here too (ADR-0007).
  class Feed < Marten::Model
    db_table :feeds

    EPOCH = Time.unix(0)

    field :id, :big_int, primary_key: true, auto: true
    field :url, :string, max_size: 2048
    field :url_key, :string, max_size: 2048, unique: true
    field :site_url, :string, max_size: 2048, null: true, blank: true
    field :title, :string, max_size: 255, blank: true
    field :language, :string, max_size: 16, null: true, blank: true
    field :etag, :string, max_size: 255, null: true, blank: true
    field :last_modified, :string, max_size: 255, null: true, blank: true
    field :active, :bool, default: true
    field :next_fetch_at, :date_time
    field :locked_until, :date_time
    field :failure_count, :int, default: 0
    field :last_error, :string, max_size: 32, null: true, blank: true
    field :last_fetched_at, :date_time, null: true, blank: true
    field :last_success_at, :date_time, null: true, blank: true
    field :last_parsed_at, :date_time, null: true, blank: true
    field :created_at, :date_time, auto_now_add: true
    field :updated_at, :date_time, auto_now: true

    db_index :feeds_due_idx, field_names: [:active, :next_fetch_at]

    before_validation :set_defaults

    private def set_defaults
      self.locked_until ||= EPOCH
      self.next_fetch_at ||= Time.utc
    end
  end
end
