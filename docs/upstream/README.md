# Upstream issue drafts

Problems found in dependencies while building Hedgerow. Each has a local workaround; the owner
files the drafts. When upstream fixes one, remove the workaround and its line here.

| Draft | Project | Local workaround | Status | Notes |
| --- | --- | --- | --- | --- |
| [marten-template-value-hash.md](marten-template-value-hash.md) | Marten | `src/ext/marten_template_value_hash.cr`, spec `spec/hedgerow/template_value_hash_spec.cr` | not filed | Found in Phase 1.4. Check first whether Marten `main` already defines `Value#hash`; a PR with the spec may be welcome instead of an issue. |
| — (PR #448 exists upstream) | Marten | `src/ext/marten_query_params_template_fix.cr`, spec `spec/hedgerow/query_params_template_fix_spec.cr` | waiting for merge | Not ours to file; when #448 is merged, re-pin Marten and delete both files (PLAN.md, Phase 1.0). |
