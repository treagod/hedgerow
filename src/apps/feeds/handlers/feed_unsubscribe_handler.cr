module Feeds
  # Leaves the feed (ADR-0006): starred entries stay, read.
  class FeedUnsubscribeHandler < Marten::Handlers::RecordDelete
    include Accounts::SignedIn
    http_method_names :post
    model Subscription
    queryset user.subscriptions
    lookup_param :id
    success_url "/"

    private def perform_deletion
      Unsubscribe.call(user, record)
    end
  end
end
