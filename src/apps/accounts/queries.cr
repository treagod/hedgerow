module Accounts
  # Portable raw SQL for accounts (ADR-0005).
  module Queries
    # Inserts a new *user* like `save!`, unless a concurrent sign-up took the e-mail address first:
    # then nothing is written and nil is returned (ADR-0005 rule 6). Returns the stored user.
    def self.insert_user(user : User) : User?
      raise Marten::DB::Errors::InvalidRecord.new(user) unless user.valid? # also runs User#normalize

      now = Time.utc
      values = [user.email, user.password, user.admin?, user.theme, user.locale, user.time_zone, now, now]
      conn = Marten::DB::Connection.default
      placeholders = (1..values.size).join(", ") { |i| conn.parameter_id_for_ordered_argument(i) }
      sql = "INSERT INTO users (email, password, admin, theme, locale, time_zone, created_at, updated_at) " \
            "VALUES (#{placeholders}) ON CONFLICT (email) DO NOTHING"
      inserted = conn.open { |db| db.exec(sql, args: values).rows_affected == 1 }
      User.get!(email: user.email) if inserted
    end
  end
end
