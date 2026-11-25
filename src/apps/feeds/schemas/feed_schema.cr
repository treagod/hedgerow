module Feeds
  class FeedSchema < Marten::Schema
    field :url, :string, max_size: 2048
  end
end
