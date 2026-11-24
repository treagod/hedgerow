module Feeds
  MAX_FOLDERS = 200 # per user (ADR-0027)

  class App < Marten::App
    label "feeds"
  end
end
