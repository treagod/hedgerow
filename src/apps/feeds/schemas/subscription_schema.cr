module Feeds
  class SubscriptionSchema < Marten::Schema
    field :title, :string, max_size: 255, required: false
    field :folder_id, :int, required: false
  end
end
