require "digest/sha256"

module Accounts
  # Sessions in the `sessions` table (ADR-0023). The cookie carries 32 random bytes; the table only
  # their SHA-256, so a copy of the database hands out no live session. A row exists only while the
  # session has data, expires 30 days after the last write and slides at most once a day.
  class SessionStore < Marten::HTTP::Session::Store::Base
    SLIDE_AFTER = 1.day
    @new_key = false
    @refresh_due = false

    def self.digest(key : String) : String
      Digest::SHA256.hexdigest(key)
    end

    def create : Nil
      @session_key = Random::Secure.urlsafe_base64(32)
      @new_key = true
      @modified = true
    end

    def flush : Nil
      if key = @session_key
        Session.filter(key_digest: self.class.digest(key)).delete
      end
      @session_hash = SessionHash.new
      @session_key = nil
      @new_key = false
      @refresh_due = false
      @modified = true
    end

    def load : SessionHash
      key = @session_key
      row = Session.filter(key_digest: self.class.digest(key), expires_at__gt: Time.utc).first if key && !key.empty?
      if row.nil?
        @session_key = nil # never adopt a key the client made up; the middleware deletes its cookie
        return SessionHash.new
      end

      @refresh_due = row.expires_at! < Time.utc + expires_in - SLIDE_AFTER
      SessionHash.from_json(row.data!)
    end

    def modified? : Bool
      super || @refresh_due
    end

    def save : Nil
      data = session_hash
      create if @session_key.nil?
      digest = self.class.digest(@session_key.not_nil!)
      rows = Session.filter(key_digest: digest)
      if data.empty?
        rows.delete
        return
      end

      now = Time.utc
      expires_at = now + expires_in
      if @new_key
        Session.create!(key_digest: digest, data: data.to_json, user_id: data["_auth_user_pk"]?.try(&.to_i64?), expires_at: expires_at)
        @new_key = false
      elsif @modified
        # A request that loaded a session before revocation must never recreate it.
        rows.filter(expires_at__gt: now).update(data: data.to_json, user_id: data["_auth_user_pk"]?.try(&.to_i64?),
          expires_at: expires_at, updated_at: now)
      elsif @refresh_due
        rows.filter(expires_at__gt: now, expires_at__lt: expires_at - SLIDE_AFTER)
          .update(expires_at: expires_at, updated_at: now)
      end
      @modified = @refresh_due = false
    end

    def clear_expired_entries : Nil
      Session.filter(expires_at__lte: Time.utc).delete
    end
  end
end

Marten::HTTP::Session::Store.register "accounts", Accounts::SessionStore
