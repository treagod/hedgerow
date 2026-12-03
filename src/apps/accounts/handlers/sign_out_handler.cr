module Accounts
  class SignOutHandler < Marten::Handler
    http_method_names :post

    # Clear-Site-Data (ADR-0021) empties Cache Storage and unregisters the service worker; cookies
    # stay, so the theme cookie survives (ADR-0013).
    def post
      MartenAuth.sign_out(request)
      response = redirect(reverse("sign_in"))
      response.headers["Clear-Site-Data"] = %("cache", "storage")
      response
    end
  end
end
