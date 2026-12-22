import CmVerify.Spec.Int

/-!
# Cmの文字列の連結と比較の意味論

文字列（`string`）の `+` による連結の値と、`==`、`!=`、`<`、`<=`、`>`、`>=` による比較の値を書く。
文字列の値は、Unicodeのスカラー値（コードポイント）の並びとして、Leanの `String` で表す。
Cmの文字列はUTF-8のバイトの並びなので、長さとバイトの値は、UTF-8に符号化した結果から求める。

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/basics/operators.md` の「文字列比較」
  - `string s1 = "abc"; string s2 = "abc"; string s3 = "def";` のとき、`(s1 == s2)` は `true`、`(s1 != s3)` は `true` である
  - 「文字列の順序比較（`<`/`<=`/`>`/`>=`）はコードポイント順で、全バックエンドで同一の結果になります」
- `docs/tutorials/ja/advanced/strings.md` の「trim()・first()/last()・埋め込みNULの規則」
  - 「埋め込みNUL（`\0`）を含む文字列は、NULの後ろまで保持されます」
  - メソッド、補間、連結、`println` の出力の「いずれもNULで打ち切られません」
- `docs/tutorials/ja/stdlib/strings/length.md`
  - `len()` はコードポイントの数、`byte_len()` はUTF-8のバイトの数を返す（`"こんにちは"` は `5` と `15`、`"😀🚀"` は `2` と `8`）
  - 「埋め込みNULを含む文字列は、文字列メソッド・補間・連結・`println` の出力でもNULの後ろまで扱われます」
- `docs/design/CANONICAL_SPEC.md` の10.4節
  - `len()` はコードポイントの数、`byte_len()` はUTF-8のバイトの数である
  - `byte_at(i)` は、バイトの添字 `i` の生のバイト（`0` から `255`）を `int` で返す
- `docs/design/CANONICAL_SPEC.md` の10.7節
  - 「`string`のペイロードはポインタではなく内容で比較する（`S::Txt("abc")` と、連結で作った同じ内容の `S::Txt(a + b)` は等しい）」
- `docs/design/cm_grammar.md` の「演算子の優先順位（低→高）」
  - `additive_expr ::= multiplicative_expr | additive_expr ('+' | '-') multiplicative_expr`（`+` は左から順に結び付く）
  - `relational_expr` と `equality_expr` は、`additive_expr` より弱く結び付く段にある（`a + b == c + d` は `(a + b) == (c + d)` である）
- `docs/releases/v0.18.0.md`
  - 「文字列の順序比較はコードポイント順で、NUL混入文字列の比較・探索も全バイトが対象になる」

規則は次のとおりである。

1. `a + b` は、`a` の内容の後ろに `b` の内容を続けた文字列である（埋め込みのNULの後ろも、そのまま続ける）
2. `a == b` は、2つの文字列の内容が同じとき（同じ長さで、全てのコードポイントが同じとき）に真になる
3. `a != b` は、`a == b` の否定である
4. `a < b` は、コードポイントの並びの辞書式の順で、`a` が `b` より前にあるときに真になる
   - 先頭から比べて、最初に違う位置のコードポイントの小さい方が前になる
   - 片方がもう片方の先頭の部分と同じなら、短い方が前になる
5. `a <= b` は `a < b` か `a == b`、`a > b` は `b < a`、`a >= b` は `b < a` か `a == b` である

仕様に明記が無く、次のように決めた（人が確認する点）。

- 連結の値
  - `+` が文字列をつなぐことは、チュートリアルの例（`part + "c"` が `"abc"` と同じ内容になる例など）と10.7節の文から読み取った
  - 結果の内容を直接に定めた節は無いので、左の被演算子の内容の後ろに、右の被演算子の内容をそのまま続けたものとした
- 「コードポイント順」の読み方
  - コードポイントの並びを先頭から比べる辞書式の順とし、先頭が同じで長さが違うときは、短い方を前とした
  - 長さの違う文字列の順を直接に定めた文は無い
- `<=` と `>` と `>=`
  - 4つの順序比較は、1つの全順序の上の比較とした（`a > b` は `b < a` と同じ値になる）
- `==` と `!=` の単位
  - コードポイントの並びが同じかどうかで決めた（正しいUTF-8の文字列では、バイトの並びが同じかどうかと一致する）
  - 文字の正規化（合成済みの文字と結合文字の並びを同じとみなす扱い）はしない
- 正しくないUTF-8のバイトを含む文字列は、Leanの `String` で表せないので、扱わない
-/

namespace CmVerify.Spec.Text

/-- 文字列のコードポイント（Unicodeのスカラー値）の並び -/
@[cm_spec] def codepoints (s : String) : List Nat := s.toList.map Char.toNat

/-- 文字列をUTF-8に符号化した、バイトの値の並び -/
@[cm_spec] def utf8 (s : String) : List Nat := s.toUTF8.toList.map UInt8.toNat

/-- `len()` の値（コードポイントの数、10.4節） -/
@[cm_spec] def len (s : String) : Nat := (codepoints s).length

/-- `byte_len()` の値（UTF-8のバイトの数、10.4節） -/
@[cm_spec] def byteLen (s : String) : Nat := (utf8 s).length

/-- `a + b` の値（`a` の内容の後ろに、`b` の内容を続ける） -/
@[cm_spec] def concat (a b : String) : String := a ++ b

/--
数の並びの辞書式の順で、左の並びが右の並びより前にあるかどうか。
最初に違う位置の小さい方が前になり、片方がもう片方の先頭の部分と同じなら、短い方が前になる。
-/
@[cm_spec] def lexLt : List Nat → List Nat → Bool
  | [], [] => false
  | [], _ :: _ => true
  | _ :: _, [] => false
  | x :: xs, y :: ys => x < y || (x == y && lexLt xs ys)

/-- `a == b` の値（内容が同じ） -/
@[cm_spec] def eq (a b : String) : Bool := codepoints a == codepoints b

/-- `a < b` の値（コードポイントの並びの辞書式の順） -/
@[cm_spec] def lt (a b : String) : Bool := lexLt (codepoints a) (codepoints b)

/-- 6つの比較の値 -/
@[cm_spec] def cmp (op : CmpOp) (a b : String) : Bool :=
  match op with
  | .eq => eq a b
  | .ne => !eq a b
  | .lt => lt a b
  | .le => lt a b || eq a b
  | .gt => lt b a
  | .ge => lt b a || eq a b

end CmVerify.Spec.Text
