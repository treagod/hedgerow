module Accounts
  class SignOutHandler < Marten::Handler
    http_method_names :post

    def post
      MartenAuth.sign_out(request)
      redirect(reverse("sign_in"))
    end
  end
end
