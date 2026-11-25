# Template hashes and NamedTuples with more than 8 keys render every attribute empty

## Problem

`Marten::Template::Value` defines `==` (comparing `raw`) but not `hash`, so it inherits
`Reference#hash`, which hashes by object identity. `Value.from` turns a `Hash` or `NamedTuple` into a
`Hash(Value, Value)` with `Value` keys, and `#resolve_attribute` looks a key up with a new
`Value.from(key)`.

Crystal's `Hash` finds keys by `==` alone only while it holds 8 entries or fewer (a linear scan).
From 9 entries on it looks keys up by hash. The new key hashes differently from the stored one, so
the lookup misses. Every attribute then renders as empty, with no error.

## Repro

```crystal
data = {"a" => "1", "b" => "2", "c" => "3", "d" => "4", "e" => "5", "f" => "6", "g" => "7", "h" => "8", "i" => "9"}
Marten::Template::Template.new("{{ data.a }}").render({"data" => data}) # => "" (expected "1")

data.delete("i")
Marten::Template::Template.new("{{ data.a }}").render({"data" => data}) # => "1"
```

The same happens with a `NamedTuple` of 9 or more keys.

## Fix

Give `Value` a hash that agrees with its `==`:

```crystal
def hash(hasher)
  @raw.hash(hasher)
end
```

Equal raw values hash alike in Crystal, including numbers of different types (`1.hash == 1.0.hash`),
so `a == b` implies `a.hash == b.hash`.
