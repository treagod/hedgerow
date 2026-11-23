require "./template/tag/import_map_tag"

module Hedgerow
  class App < Marten::App
    label "hedgerow"

    def setup
      Marten::Template::Tag.register "importmap", Hedgerow::Template::Tag::ImportMapTag
    end

    # The importmap's pin_all_from reads this directory at runtime (config/initializers/importmap.cr).
    def artifact_dirs : Array(Path)
      super << Marten.project_source_root.join("src/assets/js/controllers")
    end
  end
end
