module Feeds
  # Feed and folder pages (`layouts/page.html`). Every lookup starts from the signed-in user, so
  # another user's id is a 404.
  abstract class Page < Marten::Handler
    private def user : Accounts::User
      Accounts.current_user(request).not_nil!
    end

    private def subscription : Subscription
      @subscription ||= user.subscriptions.join(:feed).get(pk: params["id"]) || not_found!
    end

    private def folder : Folder
      @folder ||= user.folders.get(pk: params["id"]) || not_found!
    end

    private def not_found! : NoReturn
      raise Marten::HTTP::Errors::NotFound.new("Not found")
    end

    private def zone : Time::Location
      Time::Location.load(user.time_zone!)
    end

    @subscription : Subscription?
    @folder : Folder?
  end
end
