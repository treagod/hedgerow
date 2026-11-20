module Hedgerow
  # Portable raw SQL queries for the core app (ADR-0005).
  module Queries
    def self.healthy?(conn : Marten::DB::Connection::Base = Marten::DB::Connection.default) : Bool
      result = conn.open { |connection| connection.scalar("SELECT 1") }
      result == 1 || result == 1_i64
    end
  end
end
