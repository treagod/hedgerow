module Reader
  # `POST /entries/<entry id>/star`, `/unstar`, `/read`, `/unread` (ADR-0003): one row of the signed-in
  # user, changed only through UserEntry's methods. Sending one twice leaves the same state (Stage 3
  # replays them). Answers with a redirect to the form's `next`.
  class EntryChangeHandler < Marten::Handler
    include Accounts::SignedIn
    include Hedgerow::RedirectBack
    http_method_names :post

    CHANGES = %w(star unstar read unread)

    def post
      row = user.user_entries.get(entry_id: params["id"]) || raise Marten::HTTP::Errors::NotFound.new("Not found")
      case params["change"]
      when "star"   then row.star!
      when "unstar" then row.unstar!
      when "read"   then row.mark_read!
      else               row.mark_unread!
      end
      redirect(back_or(reverse("scopes:list", scope: "unread")))
    end
  end
end
