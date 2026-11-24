# ADR-0014: English and German with Marten i18n

Status: Accepted (2026-11-17)

Corrected 2026-11-24 (Phase 1.3): operator CLI output may stay English (owner's decision,
2026-11-23).

## Decision
- Available locales `en` and `de`; default and fallback `en`. Translations are YAML files in
  `src/locales/` (`en.yml`, `de.yml`), one top-level key per app (`accounts`, `feeds`, `reader`, …).
- Locale for a request: the signed-in user's `users.locale` if set, otherwise
  `Marten::Middleware::I18n` picks from `Accept-Language`. `Accounts::LocaleMiddleware` runs after
  `MartenAuth::Middleware` and activates the stored locale. The choice is a select under
  `/settings` ("Browser default", "English", "Deutsch").
- **No user-visible string in a template, handler, schema or model.** Everything goes through
  `{% translate %}` / `I18n.t`. Dates and relative times ("3 h ago") go through one helper that
  uses the locale and the user's time zone (ADR-0026).
- **Framework messages**: Marten and marten-auth ship English validation and error messages only.
  `de.yml` carries German translations under their own keys (Marten's `marten.…` namespace and
  marten-auth's), so a German form never shows an English error.
- URLs are not localized.
- Output of operator commands (`bin/manage worker`, `vacuum`, `resanitize`) is English: it is for
  the operator, not user-visible UI. The `create_admin` and `set_password` prompts from Phase 1.1
  stay translated.
- Feed and article content is never translated or altered. The reader sets `lang` on the article
  from the feed's language when it is known, so hyphenation and screen readers work.

## Consequences
- A spec loads both files and fails if a key exists in one and not the other, or if a template
  contains literal text outside a translate tag (checked with a regular expression over
  `src/apps/*/templates`). Framework keys in `de.yml` are exempt from the pairing but must exist in
  the framework's own English catalogue. A second spec submits every form with invalid input under
  `de` and fails when an error message equals the English one.
- A third language is one more YAML file and one entry in the settings.
