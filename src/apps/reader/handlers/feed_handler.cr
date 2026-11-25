require "./list_page"

module Reader
  # `/feeds/<subscription id>` and its entry URLs (ADR-0003); another user's id is a 404.
  class FeedHandler < Marten::Handlers::RecordDetail
    include ListPage
    model Feeds::Subscription
    queryset user.subscriptions.join(:feed)
    lookup_param :id

    private getter scope : Scope { Scope.feed(user, record, show_all?) }
  end
end
