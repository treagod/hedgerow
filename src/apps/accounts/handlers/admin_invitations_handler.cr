module Accounts
  # Lists invitations and creates one. The new link is shown once, in the POST response: only its
  # SHA-256 is stored (ADR-0004).
  class AdminInvitationsHandler < Marten::Handler
    http_method_names :get, :post

    def get
      render_page(nil)
    end

    def post
      _, token = Invitation.issue(admin)
      render_page("#{request.scheme}://#{request.host}#{reverse("sign_up")}?invite=#{token}")
    end

    private def admin : User
      Accounts.current_user(request).not_nil!
    end

    private def render_page(link : String?)
      zone = Time::Location.load(admin.time_zone!)
      page = Accounts.admin_page(Invitation.all.order("-created_at", "-id"), request)
      rows = page.map do |invitation|
        {
          "id"      => invitation.pk,
          "created" => I18n.l(invitation.created_at!.in(zone), format: :long),
          "expires" => I18n.l(invitation.expires_at!.in(zone), format: :long),
          "status"  => invitation.status,
        }
      end
      render "accounts/admin_invitations.html", context: {invitations: rows, any_invitations: !rows.empty?, page: page, link: link}
    end
  end
end
