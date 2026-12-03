module Reader
  # The reading shell for a list URL and its entry URLs (ADR-0003): sidebar, list and reader, all
  # rendered on the server. The including handler defines `scope`. An entry URL looks the row up
  # through the user's own rows (404 when there is none or the list does not contain it) and marks it
  # read, unless the request is a prefetch or a precache.
  module ListPage
    include Accounts::SignedIn

    PREFETCH = {"Sec-Purpose", "X-Sec-Purpose"}
    LANGUAGE = /\A[a-zA-Z]{2,3}(-[a-zA-Z0-9]{1,8})*\z/

    alias Stamp = NamedTuple(text: String, iso: String, title: String)
    alias Card = NamedTuple(url: String, title: String, summary: String?, source: String, thumb: String?,
      time: Stamp, state: NamedTuple(read: Bool, current: Bool, unsubscribed: Bool, hidden: Bool, starred: Bool, star_marker: Bool))

    macro included
      http_method_names :get
      template_name "layouts/app.html"
      before_render :add_page_context
      after_dispatch :no_store
    end

    # Read state and counts change with every open: Back loads the page again instead of the
    # browser's stored copy (the Turbo snapshot is off too, layouts/app.html).
    private def no_store : Nil
      response!.headers["Cache-Control"] = "no-store"
    end

    def get
      before # a malformed cursor answers 400 before anything is marked read
      if row = open_row
        row.mark_read! unless prefetch?
      end
      super
    end

    @open_row : Feeds::UserEntry? = nil
    @open_row_loaded = false

    # The entry of an entry URL, with its entry and feed.
    private def open_row : Feeds::UserEntry?
      return @open_row if @open_row_loaded
      @open_row_loaded = true
      return unless id = params["entry_id"]?

      row = user.user_entries.join(:entry, :feed).get(entry_id: id.as(Int64))
      raise Marten::HTTP::Errors::NotFound.new("Not found") unless row && scope.includes?(row)
      @open_row = row
    end

    # The open entry, or on a list URL the one named by `current=` (ADR-0003); it stays listed.
    private def current_row : Feeds::UserEntry?
      return open_row if open_row
      id = request.query_params["current"]?.try(&.to_i64?) || return
      row = user.user_entries.join(:entry, :feed).get(entry_id: id)
      row if row && scope.includes?(row)
    end

    private def show_all? : Bool
      request.query_params["show"]? == "all"
    end

    @before : Scope::Key? = nil
    @before_parsed = false

    # `before=<unix seconds>,<user_entries.id>`; anything else answers 400 (ADR-0003).
    private def before : Scope::Key?
      return @before if @before_parsed
      @before_parsed = true
      raw = request.query_params["before"]? || return
      seconds, comma, id = raw.partition(',')
      time = seconds.to_i64?.try { |s| Time.unix(s) rescue nil }
      row_id = id.to_i64?
      raise Marten::HTTP::Errors::SuspiciousOperation.new("Malformed cursor") unless comma == "," && time && row_id
      @before = {time, row_id}
    end

    private def prefetch? : Bool
      ListPage.prefetch?(request)
    end

    # A browser's prefetch or the service worker's precache: not a reader looking (Stage 3).
    def self.prefetch?(request : Marten::HTTP::Request) : Bool
      PREFETCH.any? { |name| request.headers[name]?.try(&.includes?("prefetch")) } ||
        request.headers["X-Hedgerow-Precache"]? == "1"
    end

    private def add_page_context : Nil
      zone = Time::Location.load(user.time_zone!)
      subscriptions = user.subscriptions.join(:feed).to_a
      by_feed = subscriptions.to_h { |subscription| {subscription.feed_id!, subscription} }
      current = current_row
      # ADR-0028's `up_to` before the page: an item that arrives in between may show, but stays unread.
      up_to = scope.up_to
      Hedgerow::Checkpoint.reach(:list_first_read)
      rows, more = scope.page(before, current)
      open = open_row

      chips = {show_all: scope.show_all?, unread_url: scope.path, all_url: "#{scope.path}?show=all"} if scope.feed_ids
      context[:scope] = {kind: scope.kind, title: scope.title, edit_url: scope.edit_url, delete_url: scope.delete_url, chips: chips}
      context[:cards] = rows.map { |row| card(row, by_feed, zone, current) }
      # Starred's first page always has its empty state: CSS shows it once no card is visible (an
      # unstarred open entry's card is hidden, `Scope#keeps?`).
      context[:empty] = before.nil? && (rows.empty? || scope.kind == "starred") ? empty_state(subscriptions) : nil # templates: only nil and false are false
      context[:pages] = pages(rows, more, current)
      context[:exhausted] = before && rows.empty? ? scope.url : nil # a cursor whose rows were read meanwhile
      context[:mark_read] = mark_read(rows, up_to)
      context[:entry] = open.try { |row| reader(row, by_feed, zone) }
      context[:sidebar] = Feeds::Sidebar.build(user, subscriptions, request.full_path)
      context[:mobile_view] = open ? "reader" : "list"
      context[:shortcuts] = user.keyboard_shortcuts?
      context[:page_title] = open ? title(open.entry!) : scope.title
    end

    private def card(row : Feeds::UserEntry, by_feed, zone : Time::Location, current : Feeds::UserEntry?) : Card
      entry = row.entry!
      published = row.published_at!
      Card.new(
        url: scope.entry_url(entry.id!), title: title(entry), summary: entry.summary_text.presence,
        source: by_feed[row.feed_id!]?.try(&.display_title) || row.feed!.title || "", thumb: image(entry.image_url),
        time: {text: Hedgerow::Dates.card(published, zone), iso: published.to_rfc3339, title: Hedgerow::Dates.absolute(published, zone)},
        state: {read: row.read?, current: current.try(&.id) == row.id, unsubscribed: !by_feed.has_key?(row.feed_id!), hidden: !scope.keeps?(row),
                starred: row.starred?, star_marker: scope.kind != "starred"}, # Starred needs no marker
      )
    end

    # ADR-0003's pagination: a `before=` page sits in the frame its predecessor's "Load more" named; a
    # full page ends with the next one, which carries `show=all` and the current entry along.
    private def pages(rows : Array(Feeds::UserEntry), more : Bool, current : Feeds::UserEntry?)
      frame = before.try { |key| "list-after-#{key[1]}" }
      last = rows.last? if more
      more = last.try do |row|
        time, id = Scope.key(row)
        url = "#{scope.path}?before=#{time.to_unix},#{id}" # numbers only: nothing to escape
        url += "&show=all" if scope.show_all?
        url += "&current=#{current.entry_id}" if current
        {frame: "list-after-#{id}", url: url}
      end
      {frame: frame, more: more}
    end

    # "Mark all read" (ADR-0028): `up_to` is the largest id in the scope when the page was read, so rows
    # that arrive later stay unread. Only on a list with cards.
    private def mark_read(rows : Array(Feeds::UserEntry), up_to : Int64?)
      return if rows.empty? || up_to.nil?
      # From a later page (no JavaScript) back to the list's start: its cursor may have nothing left.
      {url: "#{scope.path}/mark-read", up_to: up_to, next: before ? scope.url : request.full_path}
    end

    private def reader(row : Feeds::UserEntry, by_feed, zone : Time::Location)
      entry = row.entry!
      feed = row.feed!
      subscription = by_feed[row.feed_id!]?
      {
        id:          entry.id!,
        starred:     row.starred?,
        star_change: row.starred? ? "unstar" : "star",
        listed:      scope.keeps?(row), # false: its card is hidden, and list-state hides it in the live list
        read:        row.read?,
        here:        request.full_path,
        title:       title(entry),
        source:      subscription.try(&.display_title) || feed.title || "",
        feed_url:    subscription.try { |s| Marten.routes.reverse("feeds:show", id: s.id!) },
        url:         entry.url.try { |url| url if url.matches?(%r{\Ahttps?://}i) },
        lang:        feed.language.try { |lang| lang if lang.matches?(LANGUAGE) },
        byline:      {author: entry.author.presence, date: Hedgerow::Dates.absolute(row.published_at!, zone), iso: row.published_at!.to_rfc3339},
        frame_only:  false,
        full_text:   FullText.build(entry, request.full_path, lazy: true, feed_only: feed_only?(subscription)),
        nav:         {
          next:     scope.next_query(row).first.try { |other| scope.entry_url(other.entry_id!.as(Int)) },
          previous: scope.previous_query(row).first.try { |other| scope.entry_url(other.entry_id!.as(Int)) },
          back:     scope.url,
        },
      }
    end

    # The reader's own `never` (ADR-0012), unless "Load full text" brought them here (`full_text=1`).
    private def feed_only?(subscription : Feeds::Subscription?) : Bool
      subscription.try(&.full_text) == "never" && request.query_params["full_text"]? != "1"
    end

    private def title(entry : Feeds::Entry) : String
      entry.title.presence || I18n.t("reader.untitled")
    end

    private def image(url : String?) : String?
      ImageURL.sign(url) if url && url.matches?(%r{\Ahttps?://}i)
    end

    private def empty_state(subscriptions : Array(Feeds::Subscription)) : String
      return "starred" if scope.kind == "starred"
      return "no_feeds" if subscriptions.empty?
      scope.kind == "unread" || (scope.feed_ids && !scope.show_all?) ? "unread" : "other"
    end
  end
end
