module Feeds
  # Adds a feed by site or feed URL (ADR-0027). The fetch happens in this request; when discovery
  # finds several feeds, the page offers them as a choice and posts the chosen URL back here.
  class FeedNewHandler < Marten::Handlers::Schema
    http_method_names :get, :post
    schema FeedSchema
    template_name "feeds/new.html"

    before_render :add_choices

    @choices = [] of Hash(String, String)

    def process_valid_schema
      user = Accounts.current_user(request).not_nil! # the route requires a signed-in user
      case result = Subscribe.call(user, schema.url!)
      in Subscription
        redirect("/feeds/#{result.pk}")
      in Array(Fetching::Discovery::Found)
        @choices = result.map { |found| {"url" => found.url, "title" => found.feed.title.presence || found.url} }
        render_to_response(status: 200)
      end
    rescue error : Subscribe::Error
      schema.errors.add(:url, error.message.not_nil!)
      process_invalid_schema
    end

    private def add_choices : Nil
      context[:choices] = @choices
      context[:any_choices] = !@choices.empty?
    end
  end
end
