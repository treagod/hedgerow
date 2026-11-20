require "./settings_page"

module Accounts
  class SettingsHandler < SettingsPage
    http_method_names :get

    def get
      render_page
    end
  end
end
