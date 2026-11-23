module Accounts
  # Every route but the public ones needs a signed-in user; `/admin` answers 404 to everyone who is
  # not an admin (ADR-0004), `/img/` to everyone signed out (ADR-0011).
  class RequireSignIn < Marten::Middleware
    PUBLIC = {"/health", "/sign-in", "/sign-up", "/manifest.webmanifest", "/sw.js", "/offline"}

    def call(request : Marten::HTTP::Request, get_response : Proc(Marten::HTTP::Response)) : Marten::HTTP::Response
      path = request.path
      user = Accounts.current_user(request)

      if path == "/admin" || path.starts_with?("/admin/")
        raise Marten::HTTP::Errors::NotFound.new("Not found") unless user.try(&.admin?)
      elsif path.starts_with?("/img/")
        raise Marten::HTTP::Errors::NotFound.new("Not found") unless user
      elsif user.nil? && !public?(path)
        return Marten::HTTP::Response::Found.new(Marten.routes.reverse("sign_in"))
      end
      get_response.call
    end

    private def public?(path : String) : Bool
      assets = Marten.settings.assets.url
      PUBLIC.includes?(path) || (assets.starts_with?('/') && path.starts_with?(assets))
    end
  end
end
