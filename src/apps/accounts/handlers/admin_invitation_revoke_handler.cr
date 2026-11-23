module Accounts
  class AdminInvitationRevokeHandler < Marten::Handler
    http_method_names :post

    def post
      Invitation.filter(pk: params["id"]).delete
      redirect(reverse("admin_invitations"))
    end
  end
end
