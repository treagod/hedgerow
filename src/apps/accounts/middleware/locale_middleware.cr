module Accounts
  # Activates the signed-in user's stored locale; without one, Marten's Accept-Language choice
  # stands (ADR-0014). Runs after MartenAuth::Middleware.
  class LocaleMiddleware < Marten::Middleware
    def call(request : Marten::HTTP::Request, get_response : Proc(Marten::HTTP::Response)) : Marten::HTTP::Response
      if locale = Accounts.current_user(request).try(&.locale)
        ::I18n.activate(locale)
      end
      get_response.call
    end
  end
end
