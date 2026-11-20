Marten.configure do |config|
  config.importmap.as(MartenImportmap::Configuration).draw do
    pin "application", "js/application.js"
    pin_all_from "src/assets/js/controllers", under: "controllers", to: "js/controllers"
  end
end
