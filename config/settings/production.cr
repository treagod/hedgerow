Marten.configure :production do |config|
  Hedgerow::Settings.configure_production!(config, ENV)
end
