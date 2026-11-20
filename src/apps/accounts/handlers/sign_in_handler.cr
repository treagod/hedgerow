module Accounts
  class SignInHandler < Marten::Handler
    http_method_names :get, :post

    def get
      render_page(SignInSchema.new(Marten::Schema::DataHash.new))
    end

    def post
      schema = SignInSchema.new(request.data)
      if schema.valid?
        user = User.get(email: schema.email!.downcase)
        # Same message and the same bcrypt work whether or not the e-mail exists (ADR-0017).
        if user ? user.check_password(schema.password!) : Password.verify_dummy(schema.password!)
          Accounts.sign_in(request, user.not_nil!)
          return redirect(reverse("settings")) # Phase 1.4: the reading view
        end
        schema.errors.add(I18n.t("accounts.sign_in.failed"))
      end
      render_page(schema, 422)
    end

    private def render_page(schema, status = 200)
      render "accounts/sign_in.html", context: {
        schema:       schema,
        set_up:       Accounts.set_up?,
        sign_up_open: Hedgerow.settings.registration == "open",
      }, status: status
    end
  end
end
