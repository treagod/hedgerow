Marten.configure :development do |config|
  config.debug = true

  config.database do |db|
    Hedgerow::DB::Dialect.configure_database(
      db,
      ENV["DATABASE_URL"]?.try(&.strip).presence || Hedgerow::Settings::DEFAULT_DEV_DATABASE_URL,
      ENV["HEDGEROW_DATABASE_PASSWORD"]?
    )
  end
end
