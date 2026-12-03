# Extraction fixtures

Pages for `spec/apps/extraction/readability_spec.cr` (ADR-0012, PLAN Phase 2.1). One folder per
case: `page.html`, `expected.txt` (lines that must be in the extracted text), `absent.txt` (lines
that must not). `no-article` has only `page.html`: nothing may be extracted from it.

Source: every page was written for Hedgerow's specs. They are synthetic: the sites, people, places
and text are invented, and none is copied from a real page. `latin1/page.html` is labelled
ISO-8859-1 on purpose, and like such pages it holds windows-1252 punctuation (€, „ “). Licence: the same as the repository (AGPL-3.0-or-later).

`heading-permalinks` (owner-reported after Phase 3.1) has its own spec instead of a place in the
list of cases: its headings' permalinks are meant to go, which the shared check (every link kept)
would refuse.
