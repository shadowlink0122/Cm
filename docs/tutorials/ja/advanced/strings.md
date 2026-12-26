---
title: 文字列処理
parent: Tutorials
---

[English](../../en/advanced/strings.html)

# 高度な機能編 - 文字列操作

**難易度:** 🟡 中級  
**所要時間:** 20分

## 文字列メソッド

```cm
int main() {
    string str = "Hello, World!";

    int len = str.len();
    char first = str.charAt(0);  // コードポイント添字（ASCIIのみ値を返す。生バイトはbyte_at）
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

### trim()・first()/last()・埋め込みNULの規則（v0.18.0で統一）

次の3点は、全バックエンドで同じ結果になります。

- `trim()` が両端から取り除くのは、スペースと `\t`・`\n`・`\v`・`\f`・`\r` の6種類のASCII空白だけです（`std::strings::chars::is_space` と同じ集合）。NBSP（U+00A0）や全角スペース（U+3000）などのUnicodeの空白は取り除きません
- `first()` は先頭の文字、`last()` は末尾の文字を `char` で返します。`charAt(0)`・`charAt(len() - 1)` と同じ規則で、ASCIIの文字だけ値を返し、非ASCIIの文字と空文字列では `'\0'` になります。非ASCIIの値が必要な場合は `codepoint_at(i)` を使ってください
- 埋め込みNUL（`\0`）を含む文字列は、NULの後ろまで保持されます。`toUpperCase()`・`replace()`・`repeat()`・`endsWith()` などのメソッド、補間、連結、`println` の出力のいずれもNULで打ち切られません

```cm
import std::io::println;

int main() {
    // trim(): ASCII空白の6種類だけを取り除く
    string padded = " \t\v\f hi \r\n";
    println("[{padded.trim()}]");            // [hi]
    string nbsp = "\u00a0x";
    println(nbsp.trim().len());              // 2（NBSPは残る）

    // first() / last(): ASCIIの文字だけ値を返す
    string ascii = "Hello";
    println("{ascii.first()}{ascii.last()}");  // Ho
    string mixed = "abあ";
    char tail = mixed.last();
    println(tail as int);                    // 0（非ASCIIは'\0'）
    println(mixed.codepoint_at(mixed.len() - 1));  // 12354

    // 埋め込みNUL: NULの後ろまで保持される
    string nul = "A\0B";
    string lower = nul.toLowerCase();
    string joined = "<{nul}>";
    println("{lower.byte_len()} {joined.byte_len()}");  // 3 5
    return 0;
}
```

## 文字列スライス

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

## エスケープシーケンスとraw文字列

文字列・文字リテラルは次のエスケープシーケンスに対応しています（v0.17.0で`\x`/`\u`/`\U`のデコードを実装。未知のエスケープは従来のバックスラッシュ黙殺でなくコンパイルエラーになります）:

| エスケープ | 意味 |
|---|---|
| `\n` `\t` `\r` `\b` `\f` `\v` `\a` `\0` | 制御文字 |
| `\\` `\"` `\'` | バックスラッシュ・引用符 |
| `\{` `\}` `\$` | 補間のエスケープ（リテラルの`{` `}` `$`） |
| `\xHH` | 1バイト（16進2桁） |
| `\uHHHH` / `\UHHHHHHHH` | UnicodeコードポイントをUTF-8へエンコード |

```cm
string a = "\x41";        // "A"（len=1）
string e = "\u00e9";      // "é"（len=1・byte_len=2）
string g = "\U0001F600";  // "😀"
char c = '\x41';          // 'A'（charリテラルも同じエスケープ表）
```

raw文字列（バッククォート）はエスケープを解釈せず、バックスラッシュをそのまま保持します（Windowsパスや正規表現に便利）。唯一の例外はデリミタのエスケープ`` \` ``で、補間は`${expr}`のみ有効です。

```cm
string path = `C:\path\n`;   // 9文字のリテラル（\nは改行にならない）
string tick = `a\`b`;         // "a`b"
```

---

---

**前の章:** [関数ポインタ](function-pointers.html)  
**次の章:** [コンパイラの使い方](../compiler/common/usage.html)

---

**最終更新:** 2026-02-08

---

<!-- nav -->
← 前: [ラムダ式](lambda.html) ｜ [目次](index.html) ｜ 次: [スライス型](slices.html) →
