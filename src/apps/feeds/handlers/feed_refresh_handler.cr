module Feeds
  # "Refresh" and, on a gone feed, "Try again" (ADR-0007, ADR-0008): due now, active again.
  class FeedRefreshHandler < Marten::Handler
    include Accounts::SignedIn
    include Marten::Handlers::RecordRetrieving
    http_method_names :post
    model Subscription
    queryset user.subscriptions.join(:feed)
    lookup_param :id

    def post
      now = Time.utc
      feed = record.feed!
      if feed.active?
        Feed.filter(pk: feed.pk).update(next_fetch_at: now, updated_at: now)
      else
        Feed.filter(pk: feed.pk).update(active: true, failure_count: 0, next_fetch_at: now, updated_at: now)
      end
      redirect("#{reverse("feeds:edit", id: record.pk)}?saved=refresh")
    end
  end
end
