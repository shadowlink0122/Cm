---
title: String Length (len / byte_len)
---

# String Length - len() and byte_len()

Cm strings are UTF-8 encoded.
`len()` returns the number of **code points** (characters), and `byte_len()` returns the number of **UTF-8 bytes**.

> **Supported backends:** JIT / Native / WASM / JS / TS (SV resolves string lengths statically and is not supported)

---

## Basics

```cm
import std::io::println;

int main() {
    string ascii = "hello";
    println(ascii.len());       // 5
    println(ascii.byte_len());  // 5 (equal for ASCII)

    string ja = "こんにちは";
    println(ja.len());          // 5 (code points)
    println(ja.byte_len());     // 15 (3 bytes x 5 chars)

    string emoji = "😀🚀";
    println(emoji.len());       // 2
    println(emoji.byte_len());  // 8 (4 bytes x 2 chars)
    return 0;
}
```

## Notes

- In v0.17.0 the meaning of `len()` changed from byte count to code point count. ASCII-only strings are unaffected. Use `byte_len()` when you need the byte count
- Indices of `substring()` / `slice()` are code-point based (negative indices count from the end). `codepoint_at(i)` returns the Unicode scalar value at code-point index `i` as `uint` (0 when out of range)
- `chars()` returns the code points as a `uint[]` slice; iterate with `for (cp in s.chars())`
- `indexOf()` returns a code-point index (`"あいうえお".indexOf("うえ")` is 2; -1 when not found)
- `s[i]` / `charAt(i)` / `at(i)` are **codepoint-indexed** element access (same unit as `len()`; changed from byte units in v0.17.0). The `char` return type is one byte, so only ASCII values are returned faithfully; non-ASCII codepoints and out-of-range return `'\0'`. Use `codepoint_at(i)` when you need non-ASCII values
- `first()` / `last()` return the same value as `charAt(0)` / `charAt(len() - 1)` (`'\0'` for a non-ASCII character and for the empty string; unified across all backends in v0.18.0)
- Raw byte access is `byte_at(i)` (the byte-series API paired with `byte_len()`; returns the byte value 0..255 as `int` at a byte index, 0 when out of range; added in v0.17.0)
- for-in over a string (`for (char ch in s)`) is **byte-based**, unlike `s[i]` / `charAt(i)`. It iterates `byte_len()` times, and each element holds the same raw byte value (0..255) as `byte_at(i)` in a `char` (`"aé😀"` is 3 code points and 7 bytes, so the loop runs 7 times and yields `97, 195, 169, 240, 159, 152, 128`)
- To iterate by code point, loop over `s.chars()` instead (`for (cp in s.chars())` runs 3 times for `"aé😀"` and yields `97, 233, 128512`)
- The JS backend counts surrogate pairs (such as emoji) as one code point
- To build a string from raw bytes, use `std::strings::from_bytes(utiny[])` (byte sequences containing embedded NUL (0x00) are preserved; v0.17.0)
- A string containing an embedded NUL is handled past the NUL by string methods, interpolation, concatenation and `println` output as well (unified across all backends in v0.18.0)
