module Reader
  # The reader's raw SQL (AGENTS.md: raw SQL only in queries.cr).
  module Queries
    # The cursor of ADR-0003 as a row-value comparison: one index range on both databases. Written
    # as `published_at < t OR (published_at = t AND id < i)`, both walked the user's rows from the
    # newest down to the cursor.
    OLDER = "(user_entries.published_at, user_entries.id) < (?, ?)"
    NEWER = "(user_entries.published_at, user_entries.id) > (?, ?)"
  end
end
