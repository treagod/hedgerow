# `String.new(bytes, encoding, invalid: :skip)` drops valid characters about every kilobyte

## Problem

`String.encode` (used by `String.new(bytes, encoding, invalid:)` and `String#encode`) converts
through a 1024-byte output buffer and calls `Crystal::Iconv#handle_invalid` whenever `iconv`
returns `-1`. With `invalid: :skip`, `handle_invalid` then skips one input byte, whatever the
error was. But `iconv` also returns `-1` with `errno = E2BIG` when the output buffer is full, which is
not an error in the input. Every time the buffer fills, one valid input byte is lost. `IO::Decoder`
calls `handle_invalid` the same way.

Without `invalid: :skip` the `else` branch ignores `E2BIG`, so the strict mode is correct.

Found with Crystal 1.21.0 on macOS (libiconv, `//IGNORE`). Read in the source for musl (Alpine,
no `//IGNORE`): the same `handle_invalid` runs there, so the same loss is expected.

## Repro

```crystal
bytes = Bytes.new(1023, 'a'.ord.to_u8) + Bytes[0xC4, 'x'.ord.to_u8] # ISO-8859-1 "Äx", all valid
String.new(bytes, "ISO-8859-1").size                 # => 1025
String.new(bytes, "ISO-8859-1", invalid: :skip).size # => 1024, a character is gone

bytes = Bytes.new(4095, 'a'.ord.to_u8) + Bytes[0xC4, 'x'.ord.to_u8]
String.new(bytes, "ISO-8859-1", invalid: :skip).size # => 4094 (expected 4097)
```

The same happens converting UTF-8 to UTF-8 with `invalid: :skip`
(`String.new(("a" * 1023 + "äx").to_slice, "UTF-8", invalid: :skip).size # => 1024`). That matches
what an earlier experiment of ours saw: article URLs fetched as valid UTF-8 lost a letter.

## Fix

Skip a byte only when the error is about the input:

```crystal
def handle_invalid(inbuf, inbytesleft)
  if @skip_invalid
    if inbytesleft.value > 0 && Errno.value != Errno::E2BIG
      inbuf.value += 1
      inbytesleft.value -= 1
    end
  else
    # unchanged
  end
end
```

With that, the repro keeps all characters, and invalid bytes are still skipped
(`String.new(Bytes[0x61, 0xFF, 0xFE, 0x62], "UTF-8", invalid: :skip) # => "ab"`).

Before filing, check Crystal's issues for "iconv E2BIG" or "invalid: :skip drops characters"; this
may already be reported.
