# ADR-0004: Accounts, registration modes, the first admin from the command line

Status: Accepted (2026-11-17). Admin bootstrap decided by the owner on
2026-11-17.

## Context
Hedgerow is multi-user: each account has its own subscriptions, folders, read state, stars and
(Stage 3) reading positions. A self-hoster must be able to run it without an SMTP server. A public
sign-up page that hands admin rights to whoever comes first is a race on a fresh install.

## Decision
- **marten-auth** provides the user model and session sign-in: `Accounts::User < MartenAuth::User`
  (e-mail and password), `MartenAuth::Middleware` sets `request.user`. Sessions live in the
  database (ADR-0023). Added columns: `admin` (bool), `theme` (`system` / `light` / `dark`,
  ADR-0013), `locale` (nullable, ADR-0014), `time_zone` (ADR-0026).
- **First admin**: `bin/manage create_admin <email>` creates an admin account and prompts for the
  password without echo (`--password-stdin` for scripts). It is the only way to create the first
  admin. No account ever becomes admin by being first.
- **Registration** is set by `HEDGEROW_REGISTRATION`:
  - `open`: anyone can sign up.
  - `invite` (default): sign-up needs a valid invitation link.
  - `closed`: nobody can sign up.
  In every mode `/sign-up` is closed while no admin exists; it and `/sign-in` then show
  "This instance is not set up yet" and the `create_admin` command.
- **Passwords**: at least 12 characters and at most 72 bytes in UTF-8 (bcrypt ignores everything
  after byte 72, so longer input is refused with a message, never truncated). The same rule for
  sign-up, password change, `set_password` and `create_admin`.
- **Invitations**: an admin creates one under `/admin/invitations` and copies the link
  `/sign-up?invite=<token>`. A token is 32 random bytes (URL-safe base64), stored hashed (SHA-256),
  single use, valid for 7 days. There is no e-mail.
- **Admin pages** (`/admin/users`, `/admin/invitations`): list users, make or unmake an admin,
  delete a user, create and revoke invitations. An admin cannot remove the last admin.
- **Password reset without e-mail**: `bin/manage set_password <email>` prompts without echo and
  ends all of that user's sessions. A signed-in user changes the password under `/settings`.
- Users export their subscriptions and delete their own account (ADR-0029).
- **Public routes**: `/health`, `/sign-in`, `/sign-up`, static assets, `/manifest.webmanifest`,
  `/sw.js` and `/offline`. Every other handler requires a signed-in user
  (`Accounts::RequireSignIn` middleware). Admin handlers also check `admin` and answer 404 to
  everyone else.
- Every query for user data starts from `request.user` (`request.user.subscriptions`, never
  `Subscription.get(id: …)`), so one user cannot address another user's rows by id.

## Consequences
- No e-mail verification and no self-service password reset in the MVP. Stated in the README.
- Installing needs one shell command after the first start (`podman exec … bin/manage
  create_admin`); the README shows it for each way to run Hedgerow.
- Deleting a user deletes their sessions, subscriptions, folders and per-user entry rows; shared
  feeds and entries stay until the cleanup finds them unused (ADR-0025).
