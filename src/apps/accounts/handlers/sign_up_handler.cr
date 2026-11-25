module Accounts
  # Sign-up per HEDGEROW_REGISTRATION, closed while no admin exists (ADR-0004). A valid invitation
  # sent along in `open` mode is used up too; an unknown mode counts as `closed`.
  class SignUpHandler < Marten::Handler
    http_method_names :get, :post

    def get
      token = request.query_params["invite"]?
      render_page(SignUpSchema.new(Marten::Schema::DataHash{"invite" => token.to_s}),
        closed_reason(token, Invitation.find_valid(token)))
    end

    def post
      token = request.data["invite"]?.try(&.to_s)
      schema = SignUpSchema.new(request.data)
      invitation = Invitation.find_valid(token)
      if reason = closed_reason(token, invitation)
        return render_page(schema, reason, 403)
      end
      return render_page(schema, nil, 422) unless schema.valid?

      user = User.new(email: schema.email!, admin: false)
      user.set_password(schema.password!)
      inserted = nil
      created = User.transaction do
        inserted = Queries.insert_user(user)
        raise Marten::DB::Errors::Rollback.new("invitation used") if inserted && invitation && !invitation.use!(inserted)
      end
      unless new_user = inserted # a concurrent sign-up took the address after the schema checked it
        schema.errors.add(:email, I18n.t("accounts.sign_up.email_taken"))
        return render_page(schema, nil, 422)
      end
      return render_page(schema, "invite_invalid", 403) unless created

      Accounts.sign_in(request, new_user)
      redirect(reverse("settings:index")) # Phase 1.4: the reading view
    end

    private def closed_reason(token : String?, invitation : Invitation?) : String?
      return "not_set_up" unless Accounts.set_up?

      case Hedgerow.settings.registration
      when "open"
        nil
      when "invite"
        if token.nil? || token.empty?
          "invite_required"
        elsif invitation.nil?
          "invite_invalid"
        end
      else
        "closed"
      end
    end

    private def render_page(schema, closed, status = 200)
      render "accounts/sign_up.html", context: {schema: schema, closed: closed}, status: status
    end
  end
end
