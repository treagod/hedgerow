# Upstream issue drafts

Problems found in dependencies while building Hedgerow. Each has a local workaround; the owner
files the drafts. When upstream fixes one, remove the workaround and its line here.

| Draft | Project | Local workaround | Status | Notes |
| --- | --- | --- | --- | --- |
| [marten-template-value-hash.md](marten-template-value-hash.md) | Marten | `src/ext/marten_template_value_hash.cr`, spec `spec/hedgerow/template_value_hash_spec.cr` | not filed | Found in Phase 1.4. Check first whether Marten `main` already defines `Value#hash`; a PR with the spec may be welcome instead of an issue. |
| — (PR #448 exists upstream) | Marten | `src/ext/marten_query_params_template_fix.cr`, spec `spec/hedgerow/query_params_template_fix_spec.cr` | waiting for merge | Not ours to file; when #448 is merged, re-pin Marten and delete both files (PLAN.md, Phase 1.0). |
| [marten-aggregate-int64.md](marten-aggregate-int64.md) | Marten | `src/ext/marten_query_aggregate_int64.cr`, spec `spec/hedgerow/aggregate_int64_spec.cr` | not filed | Found in Phase 1.5 (`up_to` of "Mark all read" is `MAX(user_entries.id)`). Also `none.maximum` answered the whole table's maximum. `sum` and `average` were not checked. |
| [turbo-frame-advance-abort.md](turbo-frame-advance-abort.md) | Turbo | `ignoreAbort` in `src/assets/js/controllers/list_state_controller.js`, test in `e2e/reading.spec.ts` | not filed | Found in Phase 1.5 (`j`/`k` and quick Next clicks); also: the history visit after that read cancels a `_top` form sent meanwhile (no workaround, a window of milliseconds). Check Turbo `main` and its issues first; the fix is a catch around the second `responseHTML` read. |
| [marten-sqlite-add-column.md](marten-sqlite-add-column.md) | Marten | `src/ext/marten_sqlite_add_column.cr`, spec `spec/hedgerow/sqlite_add_column_spec.cr` | not filed | Found in Phase 1.5 when the owner migrated a dev database with folders (`folders.collapsed`); the rollback (`remove_column`) found by the Phase 1.5 review. `change_column` and unique constraints still rebuild the table and fail the same way on a referenced table with data. |
