module Feeds
  # A user following a feed, with an optional folder and an own title (ADR-0006).
  class Subscription < Marten::Model
    db_table :subscriptions

    field :id, :big_int, primary_key: true, auto: true
    field :user, :many_to_one, to: Accounts::User, related: :subscriptions, on_delete: :cascade
    field :feed, :many_to_one, to: Feeds::Feed, related: :subscriptions
    field :folder, :many_to_one, to: Feeds::Folder, null: true, blank: true, related: :subscriptions, on_delete: :set_null
    field :title, :string, max_size: 255, null: true, blank: true
    field :full_text, :string, max_size: 8, default: "auto" # ADR-0012
    field :created_at, :date_time, auto_now_add: true
    field :updated_at, :date_time, auto_now: true

    db_unique_constraint :subscriptions_user_feed_uniq, field_names: [:user, :feed]

    FULL_TEXT = %w(auto always never)

    # The name the user sees: their own title, else the feed's.
    def display_title : String
      title.presence || feed!.title!
    end
  end
end
