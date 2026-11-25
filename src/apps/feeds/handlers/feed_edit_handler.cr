module Feeds
  # Title and folder of a subscription, and the feed's fetch state (ADR-0008).
  class FeedEditHandler < Marten::Handlers::RecordUpdate
    include Accounts::SignedIn
    http_method_names :get, :post
    model Subscription
    queryset user.subscriptions.join(:feed)
    lookup_param :id
    schema SubscriptionSchema
    template_name "feeds/edit.html"
    record_context_name :subscription

    before_render :add_feed_context

    def process_valid_schema
      if (folder_id = schema.folder_id) && !user.folders.filter(pk: folder_id).exists?
        schema.errors.add(:folder_id, I18n.t("feeds.edit.folder_invalid"))
        return process_invalid_schema
      end
      super
    end

    def save_record : Nil
      title = schema.title.presence
      title = nil if title == record.feed!.title
      user.subscriptions.filter(pk: record.pk).update(title: title, folder_id: schema.folder_id.try(&.to_i64), updated_at: Time.utc)
    end

    def success_url
      "#{reverse("feeds:edit", id: record.pk)}?saved=1"
    end

    private def add_feed_context : Nil
      feed = record.feed!
      zone = Time::Location.load(user.time_zone!)
      context[:feed] = feed
      context[:title] = schema.title || record.title || ""
      context[:folders] = user.folders.order(:position, :name).to_a
      context[:folder_id] = schema.folder_id || record.folder_id
      context[:saved] = request.query_params["saved"]?
      context[:last_error] = feed.last_error.try { |kind| error_text(kind) }
      context[:last_success] = feed.last_success_at.try { |t| I18n.l(t.in(zone), format: :long) }
      context[:gone_since] = I18n.l((feed.last_fetched_at || feed.updated_at!).in(zone), format: :long) unless feed.active?
    end

    private def error_text(kind : String) : String
      if code = kind.lchop?("http-")
        I18n.t("feeds.errors.http", code: code)
      else
        I18n.t("feeds.errors.#{kind.tr("-", "_")}")
      end
    end
  end
end
