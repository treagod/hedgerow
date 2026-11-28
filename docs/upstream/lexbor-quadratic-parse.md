# Parsing is quadratic in nesting depth, in the options of one `<select>` and in the attributes of one tag

For lexbor (the C library, 3.0.0 as bundled by kostya/lexbor 3.6.4). Perhaps also for kostya/lexbor:
a bounded parse in the bindings would help all its users.

## Problem

Three shapes of input make `lxb_html_document_parse` take time quadratic in the input size. All are
small, and all fit in a page a server sends.

1. **Deep nesting.** Every block start tag (`<div>`, `<section>`, `<p>`, …) asks whether a `<p>` is
   in button scope. `lxb_html_tree_element_in_scope` walks the stack of open elements from the top
   until it finds a `<p>` or a scope boundary. In N nested `<div>` it walks the whole stack each time.
   A `</b>` that runs the adoption agency over a block (`<b><div></b>x`, repeated) also leaves one more
   element open each round. The spec requires these steps; browsers cap the tree depth instead
   (Blink's parser at 512 levels).
2. **Options.** `lxb_html_option_element_insert_steps` runs the selectedness setting algorithm on the
   nearest `<select>` for every option inserted, and that algorithm walks all of the select's
   options. Inserting N options costs O(N²). A `<datalist>` or options outside a select are fast.
3. **Attributes.** Each attribute of a tag is compared with all the earlier ones, twice: the
   tokenizer drops duplicates (`lxb_html_tokenizer_attr_last_duplicate`, once per attribute), and the
   tree checks the element again (`lxb_html_tree_append_attributes`). N distinct attributes on one
   tag cost O(N²).

Measured on macOS arm64, release build, `Lexbor::Parser.new(html)`:

| Input | Size | Parse |
| --- | ---: | ---: |
| `"<div>" * 10_000` | 50 KB | 70 ms |
| `"<div>" * 20_000` | 100 KB | 282 ms |
| `"<div>" * 100_000` | 1.1 MB | 9.1 s |
| `"<b><div></b>x" * 100_000` | 1.3 MB | 12.2 s |
| `"<select>" + "<option>" * 10_000` | 80 KB | 141 ms |
| `"<select>" + "<option>" * 20_000` | 160 KB | 546 ms |
| `"<select>" + "<option>" * 500_000` | 4 MB | over 10 minutes (stopped) |
| `"<datalist>" + "<option>" * 20_000` | 160 KB | 1 ms |
| `<div>` with 20,000 distinct attributes | 110 KB | 487 ms |
| `<div>` with 400,000 distinct attributes | 2.6 MB | minutes (stopped) |
| `"<a>" * 1_700_000` (for comparison) | 5.1 MB | 98 ms |

Nested `<template>` (each a scope boundary), unclosed `<b>` (no scope check), nested `<table>`,
foster parenting and `<selectedcontent>` stay linear. Memory is linear but outside the GC of a
binding: 1.7 million `<a>` took 352 MB (about 207 bytes per element).

## Repro

```crystal
require "lexbor"

started = Time.instant
Lexbor::Parser.new("<div>" * 100_000).free
puts Time.instant - started # ~9 s

started = Time.instant
Lexbor::Parser.new("<select>" + "<option>" * 20_000).free
puts Time.instant - started # ~0.5 s, and four times that for twice the options
```

## Workaround in Hedgerow

`src/ext/lexbor_bounded_parse.cr` adds `Lexbor::Parser.bounded(html, max_depth = 256,
max_options = 2_000, max_attributes = 128, max_nodes = 300_000)`. It raises `Lexbor::LibError`:

- before parsing, when the bytes hold more than `max_options` times `<option`;
- between 1 KB chunks (`lxb_html_document_parse_chunk`), when the stack of open elements holds more
  than `max_depth` elements, or the token the tokenizer is still reading has more than
  `max_attributes` attributes;
- from a token callback it sets between the tokenizer and the tree
  (`lxb_html_tokenizer_callback_token_done_set`, calling the tree's own callback after its check),
  when a finished token has more than `max_attributes` attributes or the page has more than
  `max_nodes` start tags and text tokens. Returning NULL stops the tokenizer with an error status.
  The tree's callback is put back after the parse, for later fragment parses.

The tokenizer still compares the attributes of one tag with each other before the callback sees
the token; 128 attributes per tag keep that small (5 MB of `<br>` with 128 attributes each parse in
about 240 ms). To read the stack and the callback it needs struct offsets of 3.0.0 on 64-bit
(`lxb_dom_document_t.parser` at 208, `lxb_html_tree_t.document` at 8 and `.open_elements` at 32,
and the first fields of `lxb_html_tokenizer_t` up to `token`), and it checks them against each
other at runtime (`tree->document` is the document, the tokenizer's callback context is the tree).
Upstream, a supported way to do this would help:

- a maximum depth, attribute count and node count in the parser, as browsers have a maximum depth;
  or
- an exported `lxb_html_tree_open_elements_length(tree)` and `lxb_html_document_parser(document)`
  so a caller can stop between chunks, and an accessor for the tokenizer's current token; and
- a way to run the selectedness algorithm once per `<select>` while parsing, not once per option;
- a hash or sorted check for duplicate attributes, not a scan of the earlier ones.

Before filing, check lexbor's issues for "quadratic", "deep nesting", "element_in_scope",
"selectedness" or "duplicate attribute"; some of this may be known. Only lexbor 3.0.0 was measured.
