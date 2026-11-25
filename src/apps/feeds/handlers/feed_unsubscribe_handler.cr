module Feeds
  # Leaves the feed (ADR-0006): starred entries stay, read. GET is the confirmation (a dialog).
  class FeedUnsubscribeHandler < Marten::Handlers::RecordDelete
    include SidebarPage
    http_method_names :get, :post
    model Subscription
    queryset user.subscriptions
    lookup_param :id
    template_name "feeds/unsubscribe.html"
    record_context_name :subscription
    success_url "/"

    private def perform_deletion
      Unsubscribe.call(user, record)
    end
  end
end
