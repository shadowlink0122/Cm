---
title: String Operations
parent: Tutorials
---

[日本語](../../ja/advanced/strings.html)

# Advanced - String Operations

**Difficulty:** 🟡 Intermediate  
**Time:** 20 minutes

## String Methods

```cm
int main() {
    string str = "Hello, World!";

    int len = str.len();
    char first = str.charAt(0);  // codepoint index (ASCII only; use byte_at for raw bytes)
    string sub1 = str.substring(0, 5);
    int pos = str.indexOf("World");
    string upper = str.toUpperCase();
    string lower = str.toLowerCase();
    string trimmed = "  text  ".trim();
    bool starts = str.startsWith("Hello");
    bool ends = str.endsWith("!");
    bool contains = str.contains("World");
    string repeated = "Ha".repeat(3);
    string replaced = str.replace("World", "Cm");
    return 0;
}
```

### Rules for trim(), first()/last() and embedded NUL (unified in v0.18.0)

The following three points give the same result on every backend.

- `trim()` removes only the six ASCII whitespace characters from both ends: space, `\t`, `\n`, `\v`, `\f` and `\r` (the same set as `std::strings::chars::is_space`). Unicode whitespace such as NBSP (U+00A0) or the ideographic space (U+3000) is not removed
- `first()` returns the first character and `last()` the last character as a `char`. They follow the same rule as `charAt(0)` and `charAt(len() - 1)`: only ASCII characters yield a value, while non-ASCII characters and the empty string give `'\0'`. Use `codepoint_at(i)` when you need non-ASCII values
- A string containing an embedded NUL (`\0`) keeps the bytes after the NUL. Methods such as `toUpperCase()`, `replace()`, `repeat()` and `endsWith()`, interpolation, concatenation and `println` output are never cut off at the NUL

```cm
import std::io::println;

int main() {
    // trim(): removes only the six ASCII whitespace characters
    string padded = " \t\v\f hi \r\n";
    println("[{padded.trim()}]");            // [hi]
    string nbsp = "\u00a0x";
    println(nbsp.trim().len());              // 2 (the NBSP stays)

    // first() / last(): only ASCII characters yield a value
    string ascii = "Hello";
    println("{ascii.first()}{ascii.last()}");  // Ho
    string mixed = "abあ";
    char tail = mixed.last();
    println(tail as int);                    // 0 (non-ASCII gives '\0')
    println(mixed.codepoint_at(mixed.len() - 1));  // 12354

    // Embedded NUL: the bytes after the NUL are kept
    string nul = "A\0B";
    string lower = nul.toLowerCase();
    string joined = "<{nul}>";
    println("{lower.byte_len()} {joined.byte_len()}");  // 3 5
    return 0;
}
```

## String Slicing

```cm
int main() {
    string s = "Hello, World!";

    string sub1 = s[0:5];
    string sub2 = s[7:12];
    string tail = s[7:];
    string head = s[:5];
    string copy = s[:];
    string last3 = s[-3:];
    return 0;
}
```

## Escape Sequences and Raw Strings

String and char literals support the following escape sequences (v0.17.0 implements `\x`/`\u`/`\U` decoding; unknown escapes are now compile errors instead of silently dropping the backslash):

| Escape | Meaning |
|---|---|
| `\n` `\t` `\r` `\b` `\f` `\v` `\a` `\0` | control characters |
| `\\` `\"` `\'` | backslash and quotes |
| `\{` `\}` `\$` | interpolation escapes (literal `{` `}` `$`) |
| `\xHH` | one byte (two hex digits) |
| `\uHHHH` / `\UHHHHHHHH` | Unicode code point encoded as UTF-8 |

```cm
string a = "\x41";        // "A" (len=1)
string e = "\u00e9";      // "é" (len=1, byte_len=2)
string g = "\U0001F600";  // "😀"
char c = '\x41';          // 'A' (char literals share the same escape table)
```

Raw strings (backticks) do not interpret escapes: backslashes are kept as-is (handy for Windows paths and regexes). The only exception is the delimiter escape `` \` ``, and interpolation is available via `${expr}` only.

```cm
string path = `C:\path\n`;   // a 9-character literal (\n is not a newline)
string tick = `a\`b`;         // "a`b"
```

---

**Previous:** [Function Pointers](function-pointers.html)  

---

**Last Updated:** 2026-02-08

---

<!-- nav -->
← Prev: [ラムダ式](lambda.html) | [Contents](index.html) | Next: [スライス型](slices.html) →
