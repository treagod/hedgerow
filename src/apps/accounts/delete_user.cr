module Accounts
  # Deletes a user and, through the ORM's cascades, their sessions and created invitations
  # (ADR-0029). Used by self-deletion and by the admin's "delete user".
  module DeleteUser
    # False when *user* is the last admin, or when *verified_hash* (self-deletion: the password hash
    # the typed password was checked against) is no longer the stored one, e.g. after a reset.
    def self.call(user : User, verified_hash : String? = nil) : Bool
      deleted = false
      user.without_removing_last_admin do
        # The conditional write holds the row until commit, like User#replace_password.
        next if verified_hash && User.filter(pk: user.pk, password: verified_hash).update(updated_at: Time.utc) != 1

        user.delete
        deleted = true
      end
      deleted
    end
  end
end
