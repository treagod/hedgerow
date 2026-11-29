module Feeds
  # Title and folder of a subscription, and the feed's fetch state (ADR-0008).
  class FeedEditHandler < Marten::Handlers::RecordUpdate
    include SidebarPage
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
      if (mode = schema.full_text.presence) && !Subscription::FULL_TEXT.includes?(mode)
        schema.errors.add(:full_text, I18n.t("feeds.edit.full_text_invalid"))
        return process_invalid_schema
      end
      super
    end

    def save_record : Nil
      title = schema.title.presence
      title = nil if title == record.feed!.title
      mode = schema.full_text.presence || record.full_text!
      changed = mode != record.full_text
      record.update_columns(title: title, folder_id: schema.folder_id.try(&.to_i64), full_text: mode, updated_at: Time.utc)
      Extraction::Pipeline.requalify(record.feed_id!.as(Int64)) if changed
    end

    # From the dialog back to the list, which shows the new name and folder; the page stays with a notice.
    def success_url
      modal? ? reverse("feeds:show", id: record.pk) : "#{reverse("feeds:edit", id: record.pk)}?saved=1"
    end

    private def add_feed_context : Nil
      feed = record.feed!
      zone = Time::Location.load(user.time_zone!)
      context[:feed] = feed
      context[:title] = schema.title || record.title || ""
      context[:folders] = user.folders.order(:position, :name).to_a
      context[:folder_id] = schema.folder_id || record.folder_id
      context[:full_text] = schema.full_text.presence || record.full_text
      context[:full_text_modes] = Subscription::FULL_TEXT.map { |mode| {value: mode, label: "feeds.edit.full_text_#{mode}"} }
      context[:saved] = request.query_params["saved"]?
      context[:last_error] = feed.last_error.try { |kind| error_text(kind) }
      context[:last_success] = feed.last_success_at.try { |t| Hedgerow::Dates.absolute(t, zone) }
      context[:gone_since] = Hedgerow::Dates.absolute(feed.last_fetched_at || feed.updated_at!, zone) unless feed.active?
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
