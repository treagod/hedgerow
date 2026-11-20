ENV["MARTEN_ENV"] = "test"

require "spec"
require "../src/cli"
require "marten/spec"
require "./support/accounts"
require "./support/browser"

module Marten::Spec
  def self.setup_databases
    Marten::DB::Connection.registry.values.each do |conn|
      unless conn.test_database?
        raise "No test database name is explicitly defined for database connection '#{conn.alias}'"
      end

      Hedgerow::DB::Dialect.reset_test_database!(conn)
      Hedgerow::DB::Dialect.prepare_database!(conn)
      Marten::DB::Management::Migrations::Runner.new(conn).execute
    end
  end
end

Spec.before_each do
  Marten.cache.clear
  Fetching::SafeHTTP.reset_loopback_for_specs!
end
