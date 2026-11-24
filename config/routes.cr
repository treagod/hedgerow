Marten.routes.draw do
  path "/health", Hedgerow::HealthHandler, name: "health"

  path "/sign-in", Accounts::SignInHandler, name: "sign_in"
  path "/sign-up", Accounts::SignUpHandler, name: "sign_up"
  path "/sign-out", Accounts::SignOutHandler, name: "sign_out"
  path "/settings", Accounts::SettingsHandler, name: "settings"
  path "/settings/theme", Accounts::ThemeHandler, name: "settings_theme"
  path "/settings/locale", Accounts::LocaleHandler, name: "settings_locale"
  path "/settings/time-zone", Accounts::TimeZoneHandler, name: "settings_time_zone"
  path "/settings/password", Accounts::PasswordHandler, name: "settings_password"
  path "/settings/delete-account", Accounts::DeleteAccountHandler, name: "settings_delete_account"
  path "/admin/users", Accounts::AdminUsersHandler, name: "admin_users"
  path "/admin/users/<id:pk>/admin", Accounts::AdminUserAdminHandler, name: "admin_user_admin"
  path "/admin/users/<id:pk>/delete", Accounts::AdminUserDeleteHandler, name: "admin_user_delete"
  path "/admin/invitations", Accounts::AdminInvitationsHandler, name: "admin_invitations"
  path "/admin/invitations/<id:pk>/revoke", Accounts::AdminInvitationRevokeHandler, name: "admin_invitation_revoke"

  path "/img/<sig:str>/<b64:str>", Reader::ImageProxyHandler, name: "image_proxy"

  path "/feeds/new", Feeds::FeedNewHandler, name: "feed_new"
  path "/feeds/<id:pk>/edit", Feeds::FeedEditHandler, name: "feed_edit"
  path "/feeds/<id:pk>/refresh", Feeds::FeedRefreshHandler, name: "feed_refresh"
  path "/feeds/<id:pk>/unsubscribe", Feeds::FeedUnsubscribeHandler, name: "feed_unsubscribe"
  path "/folders/new", Feeds::FolderNewHandler, name: "folder_new"
  path "/folders/<id:pk>/edit", Feeds::FolderEditHandler, name: "folder_edit"
  path "/folders/<id:pk>/delete", Feeds::FolderDeleteHandler, name: "folder_delete"
  path "/opml", Feeds::OpmlHandler, name: "opml"
  path "/opml/import", Feeds::OpmlImportHandler, name: "opml_import"
  path "/opml/export", Feeds::OpmlExportHandler, name: "opml_export"

  if (Marten.env.development? || Marten.env.test?) && Marten.settings.assets.url.starts_with?("/")
    path "#{Marten.settings.assets.url}<path:path>", Marten::Handlers::Defaults::Development::ServeAsset, name: "assets"
  end
end
