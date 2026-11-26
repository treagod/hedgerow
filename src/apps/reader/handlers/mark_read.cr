module Reader
  # `POST <list>/mark-read` (ADR-0028): marks the list's unread rows read, but only those with an id up
  # to `up_to`, the largest id the page showed; rows that arrived later stay unread. Included by a
  # subclass of the list's own handler, which brings `scope` and the 404 for another user's feed or
  # folder.
  module MarkRead
    include Hedgerow::RedirectBack

    macro included
      http_method_names :post
    end

    def post
      up_to = request.data["up_to"]?.try(&.to_s.to_i64?) || raise Marten::HTTP::Errors::SuspiciousOperation.new("Missing up_to")
      Feeds::UserEntry.mark_all_read!(scope.rows, up_to)
      redirect(back_or(scope.url))
    end
  end
end
