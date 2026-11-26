# `maximum` and `minimum` of a `big_int` column lose precision above Int32::MAX

## Problem

`Marten::DB::Query::SQL::Query#maximum` and `#minimum` turn the database's answer into a string and
parse it with `String#to_i?`, which returns an `Int32`. A value above `Int32::MAX` does not parse, so
they fall back to `to_f` and return a `Float64`. For a `big_int` column (an auto-incrementing id, a
counter) that is the wrong type above 2,147,483,647, and the wrong value from 2^53 on:
9,007,199,254,740,993 comes back as 9,007,199,254,740,992.0.

## Repro

```crystal
Article.create!(id: 2_i64 ** 53 + 1, title: "x")  # any model with a big_int primary key
Article.all.maximum(:id)                          # => 9.007199254740992e+15 (Float64)
```

## Expected

An integer answer is an `Int64` (`String#to_i64?` first, then `to_f` for decimals), so it keeps the
column's precision.

## Second problem: `none` ignores the aggregates

`Query::Set#none` swaps in an `EmptyQuery`, which overrides `count`, `exists?`, `execute`, deletes and
updates, but not `maximum` or `minimum`. Those run the query without any filter:
`Article.all.none.maximum(:id)` answers the largest id in the whole table instead of `nil`.

## Workaround in Hedgerow

`src/ext/marten_query_aggregate_int64.cr` redefines both methods to try `to_i64?` first, and makes `EmptyQuery` answer `nil` for both;
`spec/hedgerow/aggregate_int64_spec.cr` checks the type and the value above 2^53. Hedgerow sends the
largest `user_entries.id` of a list as `up_to` for "Mark all read" (ADR-0028).
