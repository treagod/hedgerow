module Accounts
  # One row per session with data (ADR-0023). `key_digest` is the SHA-256 of the cookie value.
  class Session < Marten::Model
    db_table :sessions

    field :id, :big_int, primary_key: true, auto: true
    field :key_digest, :string, max_size: 64, unique: true
    field :user, :many_to_one, to: Accounts::User, null: true, blank: true, on_delete: :cascade
    field :data, :text
    field :expires_at, :date_time, index: true
    field :created_at, :date_time, auto_now_add: true
    field :updated_at, :date_time, auto_now: true
  end
end
