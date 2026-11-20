# ADR-0029: Users can export their subscriptions and delete their account

Status: Accepted (2026-11-17)

## Context
Users of a shared instance must be able to take their data with them and to leave without asking
an admin (GDPR Articles 17 and 20). The admin's "delete user" (ADR-0004) is not enough.

## Decision
- **Export**: `/opml/export` (ADR-0027) is linked from `/settings` under "Your data". It downloads
  every subscription with its folder and title. Read state and stars are not part of the MVP export.
- **Delete account**: `/settings` has a "Delete account" section. The form needs the current
  password and is confirmed through a `popover` (ADR-0002); `POST /settings/delete-account`.
  It deletes the user in one transaction; the deletion cascades to sessions, folders,
  subscriptions, `user_entries`, invitations the user created, and (Stage 4) every AI row.
  `invitations.used_by_id` is set to null. The cascade is Marten's `on_delete: :cascade` /
  `:set_null` on each reference, run by the ORM inside that transaction; Marten migrations create
  plain foreign keys without database-level `ON DELETE` actions (corrected 2026-11-20, Phase 1.1
  review). Every new table that references a user therefore declares `on_delete:`. Shared feeds and entries go with the next cleanup
  (ADR-0025). The response signs out and sends `Clear-Site-Data` like sign-out (ADR-0021).
- The last admin cannot delete their own account; the page says to make someone else admin first
  or to use `bin/manage create_admin`.
- The same deletion code (`Accounts::DeleteUser`) runs for the admin's "delete user".

## Consequences
- Deletion is immediate and cannot be undone; backups are the operator's matter (README).
- Spec: after deletion no row with the user's id exists in any table; a wrong password deletes
  nothing; the last admin is refused.
