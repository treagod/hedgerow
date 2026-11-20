require "digest/sha256"

module Accounts
  # A single-use sign-up link, valid for 7 days; only the SHA-256 of its token is stored (ADR-0004).
  class Invitation < Marten::Model
    db_table :invitations

    LIFETIME = 7.days

    field :id, :big_int, primary_key: true, auto: true
    field :token_digest, :string, max_size: 64, unique: true
    field :created_by, :many_to_one, to: Accounts::User, on_delete: :cascade
    field :used_by, :many_to_one, to: Accounts::User, null: true, blank: true, on_delete: :set_null
    field :expires_at, :date_time
    field :used_at, :date_time, null: true, blank: true
    field :created_at, :date_time, auto_now_add: true

    # Creates an invitation and returns it with its token; the token is never stored.
    def self.issue(admin : User) : {Invitation, String}
      token = Random::Secure.urlsafe_base64(32)
      {create!(token_digest: digest(token), created_by: admin, expires_at: Time.utc + LIFETIME), token}
    end

    def self.find_valid(token : String?) : Invitation?
      return if token.nil? || token.empty?

      filter(token_digest: digest(token), used_at__isnull: true, expires_at__gt: Time.utc).first
    end

    def self.digest(token : String) : String
      Digest::SHA256.hexdigest(token)
    end

    # Claims the invitation only while it is still valid.
    def use!(user : User) : Bool
      now = Time.utc
      Invitation.filter(pk: pk, used_at__isnull: true, expires_at__gt: now).update(used_by: user, used_at: now) == 1
    end

    def status : String
      if used_at
        "used"
      elsif expires_at! < Time.utc
        "expired"
      else
        "active"
      end
    end
  end
end
