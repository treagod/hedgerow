require "./page"

module Feeds
  # Title and folder of a subscription, the feed's fetch state, refresh and unsubscribe (ADR-0008).
  class FeedEditHandler < Page
    http_method_names :get, :post

    def get
      render_page(SubscriptionSchema.new(Marten::Schema::DataHash.new))
    end

    def post
      schema = SubscriptionSchema.new(request.data)
      folder_id = schema.valid? ? schema.folder_id : nil
      if folder_id && !user.folders.filter(pk: folder_id).exists?
        schema.errors.add(:folder_id, I18n.t("feeds.edit.folder_invalid"))
      end
      return render_page(schema, status: 422) unless schema.errors.empty?

      title = schema.title.try(&.strip.presence)
      title = nil if title == subscription.feed!.title
      user.subscriptions.filter(pk: subscription.pk).update(title: title, folder_id: folder_id.try(&.to_i64), updated_at: Time.utc)
      redirect("#{reverse("feed_edit", id: subscription.pk)}?saved=1")
    end

    private def render_page(schema, status = 200)
      feed = subscription.feed!
      context[:schema] = schema
      context[:subscription] = subscription
      context[:feed] = feed
      context[:title] = schema.title || subscription.title || ""
      context[:folders] = user.folders.order(:position, :name).to_a
      context[:folder_id] = schema.folder_id || subscription.folder_id
      context[:saved] = request.query_params["saved"]?
      context[:last_error] = feed.last_error.try { |kind| error_text(kind) }
      context[:last_success] = feed.last_success_at.try { |t| I18n.l(t.in(zone), format: :long) }
      context[:gone_since] = (feed.last_fetched_at || feed.updated_at!).try { |t| I18n.l(t.in(zone), format: :long) } unless feed.active?
      render "feeds/edit.html", status: status
    end

    private def error_text(kind : String) : String
      if code = kind.lchop?("http-")
        I18n.t("feeds.errors.http", code: code)
      else
        I18n.t("feeds.errors.#{kind.tr("-", "_")}")
      end
    end
  end

  # "Refresh" and, on a gone feed, "Try again" (ADR-0007, ADR-0008): due now, active again.
  class FeedRefreshHandler < Page
    http_method_names :post

    def post
      now = Time.utc
      feed = subscription.feed!
      if feed.active?
        Feed.filter(pk: feed.pk).update(next_fetch_at: now, updated_at: now)
      else
        Feed.filter(pk: feed.pk).update(active: true, failure_count: 0, next_fetch_at: now, updated_at: now)
      end
      redirect("#{reverse("feed_edit", id: subscription.pk)}?saved=refresh")
    end
  end

  class FeedUnsubscribeHandler < Page
    http_method_names :post

    def post
      Unsubscribe.call(user, subscription)
      redirect("/")
    end
  end
end
