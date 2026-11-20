require "./template/tag/import_map_tag"

module Hedgerow
  class App < Marten::App
    label "hedgerow"

    def setup
      Marten::Template::Tag.register "importmap", Hedgerow::Template::Tag::ImportMapTag
    end
  end
end
