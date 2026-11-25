require "./settings_page"

module Accounts
  class SettingsHandler < Marten::Handlers::Template
    include SettingsPage
    http_method_names :get
  end
end
