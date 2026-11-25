module Feeds
  class FolderSchema < Marten::Schema
    field :name, :string, max_size: 100
  end
end
