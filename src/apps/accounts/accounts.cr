module Accounts
  THEMES       = %w(system light dark)
  LOCALES      = %w(en de)
  THEME_COOKIE = "hedgerow_theme"

  def self.current_user(request : Marten::HTTP::Request) : User?
    request.user.as?(User)
  end

  # True once `bin/manage create_admin` has run (ADR-0004).
  def self.set_up? : Bool
    User.filter(admin: true).exists?
  end

  # Signs in a verified user on a fresh session key (ADR-0017, ADR-0023). marten-auth only cycles
  # the key when the session had no user yet, so start from an empty session.
  def self.sign_in(request : Marten::HTTP::Request, user : User) : Nil
    request.session.flush
    MartenAuth.sign_in(request, user)
  end

  # Adds the ADR-0004 password rule's message to *field*.
  def self.check_password_rule(errors : Marten::Core::Validation::ErrorSet, field : Symbol, raw : String?) : Nil
    return if raw.nil?

    if problem = Password.problem(raw)
      errors.add(field, I18n.t(problem, min: Password::MIN_CHARS, max: Password::MAX_BYTES))
    end
  end
end
