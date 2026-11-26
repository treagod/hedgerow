module Accounts
  class User < MartenAuth::User
    db_table :users

    field :admin, :bool, default: false
    field :theme, :string, max_size: 8, default: "system", choices: THEMES
    field :locale, :string, max_size: 5, null: true, blank: true, choices: LOCALES
    field :time_zone, :string, max_size: 64
    field :keyboard_shortcuts, :bool, default: true # WCAG 2.1.4: single-key shortcuts can be turned off

    before_validation :normalize
    validate :validate_time_zone

    def check_password(raw_password : String) : Bool
      hash = password
      !hash.nil? && Password.verify(hash, raw_password)
    end

    # Callers check `Password.problem` first and show its message; this only guards the rule.
    def set_password(raw_password : String) : Nil
      if problem = Password.problem(raw_password)
        raise ArgumentError.new(problem)
      end
      self.password = Password.hash(raw_password)
    end

    def last_admin? : Bool
      admin? && User.filter(admin: true).count == 1
    end

    def without_removing_last_admin(&) : Bool
      allowed = false
      User.transaction do
        admins = User.filter(admin: true)
        # Serialize removals on both databases before checking the current set of admins.
        admins.update(admin: true)
        allowed = !admins.filter(pk: pk).exists? || admins.count > 1
        yield if allowed
      end
      allowed
    end

    def replace_password(raw_password : String) : Bool
      previous_hash = password
      set_password(raw_password)
      changed = false
      User.transaction do
        changed = User.filter(pk: pk, password: previous_hash).update(password: password, updated_at: Time.utc) == 1
        Session.filter(user: self).delete if changed
      end
      self.password = previous_hash unless changed
      changed
    end

    private def normalize
      self.email = email.try(&.strip.downcase)
      self.time_zone ||= Hedgerow.settings.default_time_zone
    end

    private def validate_time_zone
      errors.add(:time_zone, I18n.t("accounts.settings.time_zone.invalid")) unless TimeZones.valid?(time_zone)
    end
  end
end
