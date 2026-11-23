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

  if (Marten.env.development? || Marten.env.test?) && Marten.settings.assets.url.starts_with?("/")
    path "#{Marten.settings.assets.url}<path:path>", Marten::Handlers::Defaults::Development::ServeAsset, name: "assets"
  end
end
