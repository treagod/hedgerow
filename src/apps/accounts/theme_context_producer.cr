module Accounts
  # `theme` for every template: the user's, else the `hedgerow_theme` cookie, else `system`
  # (ADR-0013).
  class ThemeContextProducer < Marten::Template::ContextProducer
    def produce(request : Marten::HTTP::Request? = nil)
      return if request.nil?

      theme = Accounts.current_user(request).try(&.theme) || request.cookies[THEME_COOKIE]?
      {"theme" => THEMES.includes?(theme) ? theme : "system"}
    end
  end
end
