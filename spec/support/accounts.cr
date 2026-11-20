# Users and sessions for specs. Hashing at bcrypt cost 11 takes ~0.1 s, so users share one hash.
module SpecAccounts
  PASSWORD = "correct horse battery staple"

  @@hash : String?

  def self.password_hash : String
    @@hash ||= Accounts::Password.hash(PASSWORD)
  end

  def self.create_user(email : String, admin = false, theme = "system", locale : String? = nil) : Accounts::User
    Accounts::User.create!(email: email, password: password_hash, admin: admin, theme: theme, locale: locale)
  end
end

# The socket peer in specs: Marten's spec client has no socket, so a test sets it with this header.
class Marten::HTTP::Request
  def remote_ip_address : String?
    headers["X-Spec-Peer"]? || previous_def
  end
end
