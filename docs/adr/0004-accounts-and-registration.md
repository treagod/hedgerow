# ADR-0004: Accounts, registration modes, first user is admin

Status: Proposed (2026-11-12)

## Context
Hedgerow is multi-user: each account has its own subscriptions, folders, read state, stars and
(Stage 3) reading positions. A self-hoster must be able to run it without an SMTP server.

## Decision
- **marten-auth** provides the user model and session sign-in: `Accounts::User < MartenAuth::User`
  (e-mail and password), `MartenAuth::Middleware` sets `request.user`. Added columns: `admin`
  (bool), `theme` (`system` / `light` / `dark`, ADR-0013), `locale` (nullable, ADR-0014).
- **Registration** is set by `HEDGEROW_REGISTRATION`:
  - `open`: anyone can sign up.
  - `invite` (default): sign-up needs a valid invitation link.
  - `closed`: nobody can sign up.
- **First user**: while the users table is empty, `/sign-up` is open in every mode and the account
  created becomes `admin`. The check and the insert run in one transaction.
- **Invitations**: an admin creates one under `/admin/invitations` and copies the link
  `/sign-up?invite=<token>`. A token is 32 random bytes (URL-safe base64), stored hashed (SHA-256),
  single use, valid for 7 days. There is no e-mail.
- **Admin pages** (`/admin/users`, `/admin/invitations`): list users, make or unmake an admin,
  delete a user, create and revoke invitations. An admin cannot remove the last admin.
- **Password reset without e-mail**: `bin/manage set_password <email>` prompts without echo. A
  signed-in user changes the password under `/settings`.
- Every handler except `/health`, `/sign-in`, `/sign-up` and static assets requires a signed-in
  user (`Accounts::RequireSignIn` middleware). Admin handlers also check `admin`.
- Every query for user data starts from `request.user` (`request.user.subscriptions`, never
  `Subscription.get(id: …)`), so one user cannot address another user's rows by id.

## Consequences
- No e-mail verification and no self-service password reset in the MVP. Stated in the README.
- Deleting a user deletes their subscriptions, folders and per-user entry rows; shared feeds and
  entries stay until the cleanup task finds them unused (ADR-0006).
