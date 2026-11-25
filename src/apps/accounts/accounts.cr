module Accounts
  THEMES          = %w(system light dark)
  LOCALES         = %w(en de)
  THEME_COOKIE    = "hedgerow_theme"
  ADMIN_PAGE_SIZE = 50

  # The `?page=` page of an admin list; *records* must have a total order. A missing or unparsable
  # number is page 1, one past the end is the last page.
  def self.admin_page(records : Marten::DB::Query::Set(M), request : Marten::HTTP::Request) forall M
    number = request.query_params["page"]?.try(&.to_i?) || 1
    records.paginator(ADMIN_PAGE_SIZE).page(Math.max(number, 1))
  end

  def self.current_user(request : Marten::HTTP::Request) : User?
    request.user.as?(User)
  end

  # For handlers behind RequireSignIn (ADR-0004), which sends everyone else away first.
  module SignedIn
    private def user : User
      request.user!.as(User)
    end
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
