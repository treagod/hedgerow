module Feeds
  # What the sidebar shows (ADR-0003, ADR-0008): the lists with their counts, folders with their feeds,
  # then the feeds without a folder. Plain values only: templates do not render records.
  module Sidebar
    PROBLEM_FAILURES = 10 # ADR-0008: from 10 consecutive failures on, the feed is flagged

    alias ScopeLink = NamedTuple(kind: String, label: String, url: String, icon: String, count: Int64, current: Bool)
    alias FeedLink = NamedTuple(url: String, title: String, count: Int64, problem: Bool, current: Bool)
    alias FolderLink = NamedTuple(id: Int64, url: String, toggle_url: String, name: String, count: Int64, current: Bool, collapsed: Bool, feeds: Array(FeedLink))

    ICONS = {"unread" => "inbox", "starred" => "star", "today" => "calendar", "all" => "layers"} # ADR-0015

    # *subscriptions* come with their feeds; *path* is the page the sidebar sits on.
    def self.build(user : Accounts::User, subscriptions : Array(Subscription), path : String?)
      current = path.try { |p| scope_path(p) }
      counts = Queries.unread_counts(user.id!.to_i64)
      starred = user.user_entries.filter(starred: true).count.to_i64

      links = subscriptions.sort_by(&.display_title.downcase).map do |subscription|
        feed = subscription.feed!
        url = Marten.routes.reverse("feeds:show", id: subscription.id!)
        {subscription.folder_id, FeedLink.new(
          url: url, title: subscription.display_title, count: counts.fetch(subscription.feed_id!, 0_i64),
          problem: feed.failure_count! >= PROBLEM_FAILURES || !feed.active?, current: url == current)}
      end

      by_folder = links.group_by(&.[0])
      folders = user.folders.order(:position, :name).map do |folder|
        feeds = by_folder.fetch(folder.id, [] of typeof(links.first)).map(&.[1])
        url = Marten.routes.reverse("folders:show", id: folder.id!)
        FolderLink.new(id: folder.id!.to_i64, url: url, toggle_url: Marten.routes.reverse("folders:toggle", id: folder.id!), name: folder.name!,
          count: feeds.sum(&.[:count]), current: url == current, collapsed: folder.collapsed!, feeds: feeds)
      end

      scopes = ICONS.map do |kind, icon|
        url = Marten.routes.reverse("scopes:list", scope: kind)
        count = {"unread" => counts.values.sum, "starred" => starred}.fetch(kind, 0_i64)
        ScopeLink.new(kind: kind, label: I18n.t("reader.scopes.#{kind}"), url: url, icon: icon, count: count, current: url == current)
      end

      {
        scopes: scopes, folders: folders, feeds: by_folder.fetch(nil, [] of typeof(links.first)).map(&.[1]),
        any_feeds: !(folders.empty? && links.empty?), return_to: path,
        settings: path.try(&.starts_with?("/settings")) || false,
      }
    end

    # The list a page belongs to: "/feeds/3/entries/9?show=all" → "/feeds/3".
    def self.scope_path(path : String) : String
      path.partition('?')[0].sub(%r{/entries/\d+\z}, "")
    end
  end

  # Pages outside the lists (settings, admin, feed and folder forms) sit in the shell too:
  # layouts/page.html with the sidebar. A request from the `modal` frame (the sidebar's add-feed,
  # new-folder and OPML links) gets layouts/modal.html instead, a <dialog> without the shell.
  module SidebarPage
    include Accounts::SignedIn

    macro included
      before_render :add_shell_context
      after_dispatch :shell_headers
    end

    # One URL, two answers (the page, or the dialog for the `modal` frame): caches must keep both.
    # The sidebar's counts change with every open: Back loads the page again (like Reader::ListPage).
    private def shell_headers : Nil
      response!.headers.patch_vary("Turbo-Frame")
      response!.headers["Cache-Control"] = "no-store"
    end

    # Asked for by the `modal` frame: the answer is the dialog.
    private def modal? : Bool
      request.headers["Turbo-Frame"]? == "modal"
    end

    private def add_shell_context : Nil
      modal = modal?
      context[:modal] = modal
      context[:layout] = modal ? "layouts/modal.html" : "layouts/page.html"
      # A form re-rendered after a POST (422) is no page to return to: the theme form then goes to /settings.
      path = request.get? ? request.full_path : nil
      context[:sidebar] = Sidebar.build(user, user.subscriptions.join(:feed).to_a, path) unless modal
    end
  end
end
