require "../spec_helper"

describe Hedgerow::HealthHandler do
  it "advertises only safe methods" do
    response = Marten::Spec.client.options("/health")
    response.headers["Allow"].should eq "GET, HEAD, OPTIONS"
  end

  it "answers 200 ok after running SELECT 1 against the database" do
    response = Marten::Spec.client.get("/health")

    response.status.should eq 200
    response.content.should eq "ok"
    response.content_type.should start_with("text/plain")
  end

  it "answers 503 when the database is unreachable" do
    db_config = Marten::Conf::GlobalSettings::Database.new("unreachable")
    db_config.retry_attempts = 1
    db_config.retry_delay = 0.0
    Hedgerow::DB::Dialect.configure_database(
      db_config,
      "sqlite:///nonexistent-hedgerow-health-dir/missing.db"
    )
    unreachable_conn = Marten::DB::Connection::SQLite.new(db_config)

    Hedgerow::HealthHandler.with_connection(unreachable_conn) do
      response = Marten::Spec.client.get("/health")

      response.status.should eq 503
      response.content.should_not eq "ok"
    end
  end
end
