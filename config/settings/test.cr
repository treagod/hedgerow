Marten.configure :test do |config|
  config.debug = false
  config.allowed_hosts = ["127.0.0.1", "localhost"]

  config.database do |db|
    Hedgerow::DB::Dialect.configure_database(
      db,
      ENV["DATABASE_URL"]?.try(&.strip).presence || Hedgerow::Settings::DEFAULT_TEST_DATABASE_URL,
      ENV["HEDGEROW_DATABASE_PASSWORD"]?
    )
  end
end
