require "../hedgerow/record_id_parameter" # `<id:pk>`, registered before the maps are drawn

module Accounts
  SETTINGS_ROUTES = Marten::Routing::Map.draw do
    path "", SettingsHandler, name: "index"
    path "/theme", ThemeHandler, name: "theme"
    path "/locale", LocaleHandler, name: "locale"
    path "/time-zone", TimeZoneHandler, name: "time_zone"
    path "/shortcuts", ShortcutsHandler, name: "shortcuts"
    path "/password", PasswordHandler, name: "password"
    path "/delete-account", DeleteAccountHandler, name: "delete_account"
  end

  ADMIN_ROUTES = Marten::Routing::Map.draw do
    path "/users", AdminUsersHandler, name: "users"
    path "/users/<id:pk>/admin", AdminUserAdminHandler, name: "user_admin"
    path "/users/<id:pk>/delete", AdminUserDeleteHandler, name: "user_delete"
    path "/invitations", AdminInvitationsHandler, name: "invitations"
    path "/invitations/<id:pk>/revoke", AdminInvitationRevokeHandler, name: "invitation_revoke"
  end
end
