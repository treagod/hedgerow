module Reader
  # One list of ADR-0003: which of the user's rows it shows, its URL and its title. Every query starts
  # from the user's own `user_entries`, ordered `published_at DESC, id DESC`.
  struct Scope
    PAGE_SIZE = 30
    STATES    = %w(unread starred today all)

    # The cursor of ADR-0003: `published_at` and `user_entries.id`.
    alias Key = {Time, Int64}

    getter kind : String
    getter path : String
    getter title : String
    getter feed_ids : Array(Int64)? # nil: every feed (state and time lists)
    getter? show_all : Bool
    getter edit_url : String?
    getter delete_url : String? # unsubscribe, or delete the folder

    # Today's start, taken once: every query of a request uses the same day.
    @since : Time? = nil

    def initialize(@user : Accounts::User, @kind, @path, @title, @feed_ids = nil, @show_all = false, @edit_url = nil, @delete_url = nil, @since = nil)
    end

    def self.state(user : Accounts::User, kind : String, now : Time = Time.utc) : Scope
      since = Hedgerow::Dates.start_of_today(Time::Location.load(user.time_zone!), now) if kind == "today"
      new(user, kind, Marten.routes.reverse("scopes:list", scope: kind), I18n.t("reader.scopes.#{kind}"), since: since)
    end

    def self.feed(user : Accounts::User, subscription : Feeds::Subscription, show_all : Bool) : Scope
      new(user, "feed", Marten.routes.reverse("feeds:show", id: subscription.id!), subscription.display_title,
        [subscription.feed_id!.as(Int64)], show_all, Marten.routes.reverse("feeds:edit", id: subscription.id!),
        Marten.routes.reverse("feeds:unsubscribe", id: subscription.id!))
    end

    def self.folder(user : Accounts::User, folder : Feeds::Folder, show_all : Bool) : Scope
      feed_ids = user.subscriptions.filter(folder_id: folder.id).map(&.feed_id!.as(Int64))
      new(user, "folder", Marten.routes.reverse("folders:show", id: folder.id!), folder.name!,
        feed_ids, show_all, Marten.routes.reverse("folders:edit", id: folder.id!),
        Marten.routes.reverse("folders:delete", id: folder.id!))
    end

    def self.key(row : Feeds::UserEntry) : Key
      {row.published_at!, row.id!.to_i64}
    end

    # The scope's rows, unordered.
    def rows : Marten::DB::Query::Set(Feeds::UserEntry)
      rows = @user.user_entries.all
      case kind
      when "unread"  then rows.filter(read: false)
      when "starred" then rows.filter(starred: true)
      when "today"   then rows.filter(published_at__gte: @since.not_nil!)
      when "all"     then rows
      else
        ids = feed_ids.not_nil!
        rows = ids.empty? ? rows.none : rows.filter(feed_id__in: ids)
        show_all? ? rows : rows.filter(read: false)
      end
    end

    # Feed and folder lists contain only their feeds' rows; the others any row of the user (ADR-0003).
    def includes?(row : Feeds::UserEntry) : Bool
      feed_ids.nil? || feed_ids.not_nil!.includes?(row.feed_id!)
    end

    def url : String
      show_all? ? "#{path}?show=all" : path
    end

    def entry_url(entry_id : Int) : String
      "#{path}/entries/#{entry_id}#{show_all? ? "?show=all" : ""}"
    end

    # The rows after the cursor *before*, newest first; a page is its first PAGE_SIZE.
    def page_query(before : Key? = nil) : Marten::DB::Query::Set(Feeds::UserEntry)
      query = rows.join(:entry, :feed).order("-published_at", "-id")
      before ? Scope.older(query, before) : query
    end

    # The page with *extra* (the open entry) in its place when it sorts onto this page, so the open
    # entry stays in its list after it was marked read (ADR-0003). *extra* comes with entry and feed.
    def page(before : Key?, extra : Feeds::UserEntry?) : Array(Feeds::UserEntry)
      page = page_query(before)[0...PAGE_SIZE].to_a
      return page if extra.nil? || page.any? { |row| row.id == extra.id }

      key = Scope.key(extra)
      return page if before && (key <=> before) >= 0                              # an earlier page's
      return page if page.size >= PAGE_SIZE && (key <=> Scope.key(page.last)) < 0 # a later page's
      (page << extra).sort_by! { |row| Scope.key(row) }.reverse!.first(PAGE_SIZE)
    end

    # The neighbours of *row* in the scope's order (take `.first`): the next is older, the previous newer.
    def next_query(row : Feeds::UserEntry) : Marten::DB::Query::Set(Feeds::UserEntry)
      Scope.older(rows.order("-published_at", "-id"), Scope.key(row))
    end

    def previous_query(row : Feeds::UserEntry) : Marten::DB::Query::Set(Feeds::UserEntry)
      Scope.newer(rows.order("published_at", "id"), Scope.key(row))
    end

    # `published_at < t OR (published_at = t AND id < i)` (ADR-0003), as one index range.
    def self.older(query : Marten::DB::Query::Set(Feeds::UserEntry), key : Key) : Marten::DB::Query::Set(Feeds::UserEntry)
      query.filter(Queries::OLDER, [key[0].to_utc, key[1]])
    end

    def self.newer(query : Marten::DB::Query::Set(Feeds::UserEntry), key : Key) : Marten::DB::Query::Set(Feeds::UserEntry)
      query.filter(Queries::NEWER, [key[0].to_utc, key[1]])
    end
  end
end
