require "crypto/bcrypt"
require "crypto/bcrypt/password"

module Accounts
  # Password rules and hashing (ADR-0004).
  #
  # Crystal's `Crypto::Bcrypt` String API counts the terminating NUL against its 72-byte limit and so
  # refuses a password of exactly 72 bytes. bcrypt itself takes the password bytes plus NUL, cut at 72
  # bytes; this module builds that key and uses the Bytes API, so hashes for passwords up to 71 bytes
  # are identical to `Crypto::Bcrypt::Password.create`, and 72 bytes work as ADR-0004 requires.
  module Password
    MIN_CHARS = 12
    MAX_BYTES = 72
    COST      = 11

    # A public test password's bcrypt hash at COST, prepared before any request.
    private DUMMY_HASH = "$2a$11$06aCX3gdBRmNql9NXe9ZcO/pDqvLM/NNXi83RRz8jHRJ9Zd0Aqn5K"

    # The locale key of the rule *raw* breaks, or nil.
    def self.problem(raw : String) : String?
      return "accounts.password_rules.too_short" if raw.size < MIN_CHARS
      return "accounts.password_rules.too_long" if raw.bytesize > MAX_BYTES
    end

    def self.hash(raw : String) : String
      Crypto::Bcrypt.new(key(raw), Random::Secure.random_bytes(Crypto::Bcrypt::SALT_SIZE), COST).to_s
    end

    def self.verify(hash : String, raw : String) : Bool
      return false if raw.bytesize > MAX_BYTES # bcrypt would ignore the rest

      stored = Crypto::Bcrypt::Password.new(hash)
      salt = Crypto::Bcrypt::Base64.decode(stored.salt, Crypto::Bcrypt::SALT_SIZE)
      Crypto::Subtle.constant_time_compare(Crypto::Bcrypt.new(key(raw), salt, stored.cost).to_s, hash)
    rescue Crypto::Bcrypt::Error
      false
    end

    # The same work as a real check, for a failed sign-in with an unknown e-mail (ADR-0017).
    def self.verify_dummy(raw : String) : Bool
      verify(DUMMY_HASH, raw)
      false
    end

    private def self.key(raw : String) : Bytes
      bytes = raw.to_slice
      key = Bytes.new(Math.min(bytes.size + 1, MAX_BYTES)) # zero-filled: the NUL is already there
      bytes[0, Math.min(bytes.size, MAX_BYTES)].copy_to(key)
      key
    end
  end
end
