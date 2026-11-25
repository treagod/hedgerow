module Feeds
  # Read and star state of one user for one entry (ADR-0006). `feed_id` and `published_at` are copies
  # written only by `Feeds::Ingest`; every state change goes through the methods below, which touch
  # `updated_at` (ADR-0018).
  class UserEntry < Marten::Model
    db_table :user_entries

    field :id, :big_int, primary_key: true, auto: true
    field :user, :many_to_one, to: Accounts::User, related: :user_entries, on_delete: :cascade
    field :entry, :many_to_one, to: Feeds::Entry, related: :user_entries, on_delete: :cascade
    field :feed, :many_to_one, to: Feeds::Feed, related: :user_entries
    field :published_at, :date_time
    field :read, :bool, default: false
    field :starred, :bool, default: false
    field :starred_at, :date_time, null: true, blank: true
    field :created_at, :date_time, auto_now_add: true
    field :updated_at, :date_time, auto_now: true

    db_unique_constraint :user_entries_user_entry_uniq, field_names: [:user, :entry]
    db_index :user_entries_unread_idx, field_names: [:user, :read, :published_at]
    db_index :user_entries_starred_idx, field_names: [:user, :starred, :published_at]
    db_index :user_entries_feed_idx, field_names: [:user, :feed, :published_at]
    db_index :user_entries_changed_idx, field_names: [:user, :updated_at]
    db_index :user_entries_recent_idx, field_names: [:user, :published_at, :id] # All and Today (ADR-0003)
    db_index :user_entries_unread_feed_idx, field_names: [:user, :read, :feed]  # the sidebar counts, from the index alone

    # Each returns whether the row changed; an unchanged row keeps its `updated_at`.
    def mark_read! : Bool
      change(UserEntry.filter(pk: pk, read: false)) { |now| {read: true, updated_at: now} }
    end

    def mark_unread! : Bool
      change(UserEntry.filter(pk: pk, read: true)) { |now| {read: false, updated_at: now} }
    end

    def star! : Bool
      change(UserEntry.filter(pk: pk, starred: false)) { |now| {starred: true, starred_at: now, updated_at: now} }
    end

    def unstar! : Bool
      change(UserEntry.filter(pk: pk, starred: true)) { |now| {starred: false, starred_at: nil, updated_at: now} }
    end

    # Marks the unread rows of *rows* read, only up to the id *up_to* (ADR-0028). Returns the count.
    def self.mark_all_read!(rows : Marten::DB::Query::Set(UserEntry), up_to : Int64 = Int64::MAX) : Int64
      rows.filter(read: false, id__lte: up_to).update(read: true, updated_at: Time.utc).to_i64
    end

    # Either way the row now holds the new state: unchanged means another request got there first.
    # Its relations stay loaded (a reload would drop them).
    private def change(row : Marten::DB::Query::Set(UserEntry), &)
      values = yield Time.unix_ms(Time.utc.to_unix_ms) # what both databases store
      changed = row.update(values) == 1
      values.each { |name, value| set_field_value(name, value) if changed || name != :updated_at }
      changed
    end
  end
end
