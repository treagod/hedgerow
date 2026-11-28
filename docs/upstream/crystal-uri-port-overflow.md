# `URI.parse` raises OverflowError for a port beyond Int32

For Crystal (stdlib), checked on 1.21.0.

## Problem

`URI::Parser#parse_port` adds up the port's digits with `(memo * 10) + digit` on an `Int32`. A port
of ten or more digits overflows, and the checked arithmetic raises `OverflowError`. Everything else
the parser rejects raises `URI::Error`, so callers rescue `URI::Error` only, and a URL taken from a
page or a feed crashes them. The `sanitize` shard is one: `HTMLSanitizer` rescues `URI::Error`
around `URI.parse`.

## Repro

```crystal
require "uri"

URI.parse("http://example.test:99999999999/") # OverflowError: Arithmetic overflow
URI.parse("http://example.test:99999/")       # port 99999: values above 65535 are accepted
```

## Workaround in Hedgerow

`src/ext/crystal_uri_port_overflow.cr` wraps `URI::Parser#parse_port` and raises
`URI::Error("Invalid URI: bad port at character N")` instead. Spec:
`spec/hedgerow/uri_port_overflow_spec.cr`.

## Suggestion

Raise `URI::Error` for a port that does not fit (or that exceeds 65535, if the parser should
validate the range; its comments say it deliberately does not). Before filing, search Crystal's
issues for "URI port overflow".
