module Accounts
  class SignInHandler < Marten::Handlers::Schema
    http_method_names :get, :post # the generic handler also answers PUT
    schema SignInSchema
    template_name "accounts/sign_in.html"
    success_route_name "settings:index" # Phase 1.4: the reading view

    before_render :add_page_context

    def process_valid_schema
      user = User.get(email: schema.email!.downcase)
      # Same message and the same bcrypt work whether or not the e-mail exists (ADR-0017).
      if user ? user.check_password(schema.password!) : Password.verify_dummy(schema.password!)
        Accounts.sign_in(request, user.not_nil!)
        return super
      end
      schema.errors.add(I18n.t("accounts.sign_in.failed"))
      process_invalid_schema
    end

    private def add_page_context : Nil
      context[:set_up] = Accounts.set_up?
      context[:sign_up_open] = Hedgerow.settings.registration == "open"
    end
  end
end
