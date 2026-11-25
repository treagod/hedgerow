module Feeds
  # "Refresh" and, on a gone feed, "Try again" (ADR-0007, ADR-0008): due now, active again.
  class FeedRefreshHandler < Marten::Handler
    include Accounts::SignedIn
    http_method_names :post

    def post
      subscription = user.subscriptions.join(:feed).get(pk: params["id"]) || raise Marten::HTTP::Errors::NotFound.new("Not found")
      now = Time.utc
      feed = subscription.feed!
      if feed.active?
        Feed.filter(pk: feed.pk).update(next_fetch_at: now, updated_at: now)
      else
        Feed.filter(pk: feed.pk).update(active: true, failure_count: 0, next_fetch_at: now, updated_at: now)
      end
      redirect("#{reverse("feeds:edit", id: subscription.pk)}?saved=refresh")
    end
  end
end
