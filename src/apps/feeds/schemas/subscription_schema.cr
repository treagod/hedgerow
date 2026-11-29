module Feeds
  class SubscriptionSchema < Marten::Schema
    field :title, :string, max_size: 255, required: false
    field :folder_id, :int, required: false
    field :full_text, :string, max_size: 255, required: false # ADR-0012: auto, always, never; checked by the handler
  end
end
