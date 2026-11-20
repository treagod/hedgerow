module Accounts
  # Deletes a user and, through the ORM's cascades, their sessions and created invitations
  # (ADR-0029). Used by self-deletion and by the admin's "delete user".
  module DeleteUser
    # False when *user* is the last admin.
    def self.call(user : User) : Bool
      user.without_removing_last_admin { user.delete }
    end
  end
end
