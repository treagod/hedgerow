module Accounts
  # Mirrors the signed-in user's theme into the `hedgerow_theme` cookie, so signed-out pages in this
  # browser render the same theme (ADR-0013).
  class ThemeCookieMiddleware < Marten::Middleware
    def call(request : Marten::HTTP::Request, get_response : Proc(Marten::HTTP::Response)) : Marten::HTTP::Response
      response = get_response.call
      user = Accounts.current_user(request)
      if user && request.cookies[THEME_COOKIE]? != user.theme
        response.cookies.set(
          THEME_COOKIE, user.theme!,
          expires: Time.utc + 365.days,
          secure: Hedgerow.settings.enforce_https?,
          http_only: true,
          same_site: "Lax"
        )
      end
      response
    end
  end
end
