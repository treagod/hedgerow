module Feeds
  class FeedSchema < Marten::Schema
    field :url, :string, max_size: 2048
  end

  class SubscriptionSchema < Marten::Schema
    field :title, :string, max_size: 255, required: false
    field :folder_id, :int, required: false
  end

  class FolderSchema < Marten::Schema
    field :name, :string, max_size: 100
  end

  class OpmlSchema < Marten::Schema
    field :file, :file
  end
end
