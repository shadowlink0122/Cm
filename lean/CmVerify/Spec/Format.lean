import CmVerify.Spec.Float
import CmVerify.Spec.Text
import CmVerify.Witness

/-!
# 値を文字列にする規則と、書式の指定の意味論

補間のプレースホルダ `{値:指定}` の、値と指定から決まる文字列を定める。

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/basics/string-interpolation.md` の「フォーマット指定子」
  - 基数の `x`、`X`、`b`、`o`、小数点以下の桁数 `.2`、幅、整列の `<` `^` `>`、ゼロ埋め、フィルの文字、科学記法の `e`、文字コードの `c` と、それぞれの例
  - 「C/printf互換の仕様です」（幅だけの指定では、数値は右詰めにする。ゼロ埋めは、符号を先頭に保つ。科学記法の精度は、省くと6桁で、指数は2桁にゼロ埋めする）
  - 精度の指定の丸めは、「printfと同じ半偶数丸め」である
- `docs/architecture/codegen-native/numeric-and-casts.md` の「浮動小数の書式化: 最短round-trip表現」
  - 精度を指定しない浮動小数は、元の値に戻る最も少ない桁数の10進の表記にする（`float` と `ufloat` は、`float` の値に戻る桁数で決める）
  - 整形は、JavaScriptの数値から文字列への規則に合わせる（小数点の位置が -6 より大きく 21 以下なら10進の表記、それ以外は指数の表記。`-0.0` は `0`）
  - NaNと無限大は `nan`、`inf`、`-inf` である

仕様に明記が無く、次のように決めた（人が確認する点）。

- 負の整数の基数つきの表記は、2の補数の値の表記にする（32ビット以下の型は32ビット、64ビットの型は64ビット。`printf` と同じ）
- 中央に寄せるときに余りが奇数なら、右側を1つ多くする（文書の例 `[ 255  ]` と同じ）
- 幅は、文字の数（コードポイントの数）で数える
- 精度を指定した負の値が、丸めて0になるときも、符号を残す（`printf` と同じ）
- 次の値の文字列は、文書から1つに決まらないので、規定しない（`none` にする）
  - 幅だけを指定した、文字列、`bool`、`char`（既定の整列は、数値の右詰めだけが書かれている）
  - `-0.0` に、精度か科学記法を指定したもの（C言語の `printf` は `-0.00` にする）
  - NaNと無限大のゼロ埋め（C言語の `printf` は空白で埋める）
  - 精度を指定しない `float` の整数の値で、`float` の値に戻る最も少ない桁数の表記と、値そのものの表記が違うもの（`1e15` を `float` にした値など。「整数値のdoubleは整数として出力する」とだけ書かれている）
-/

namespace CmVerify.Spec.Format

/-! ## 書式の指定 -/

/-- 整列 -/
inductive Align where
  | left | right | center
  deriving Repr, DecidableEq, Inhabited

/-- 基数、文字コード、科学記法 -/
inductive Kind where
  | hex | hexUpper | binary | octal | char | scientific
  deriving Repr, DecidableEq, Inhabited

/-- 書式の指定 -/
structure Spec where
  /-- 埋める文字と、整列 -/
  align : Option (Char × Align) := none
  /-- 0で埋めるか -/
  zero : Bool := false
  width : Nat := 0
  prec : Option Nat := none
  kind : Option Kind := none
  deriving Repr, DecidableEq, Inhabited

def Align.symbol : Align → Char
  | .left => '<' | .right => '>' | .center => '^'

def Kind.symbol : Kind → Char
  | .hex => 'x' | .hexUpper => 'X' | .binary => 'b' | .octal => 'o' | .char => 'c' | .scientific => 'e'

/-- プレースホルダの `:` の後ろに書く表記（埋める文字が空白のときは、書かない） -/
def Spec.text (s : Spec) : String :=
  let align := match s.align with
    | none => ""
    | some (fill, a) => (if fill == ' ' then "" else fill.toString) ++ a.symbol.toString
  align ++ (if s.zero then "0" else "") ++ (if s.width == 0 then "" else toString s.width) ++
    (match s.prec with | none => "" | some p => s!".{p}") ++ (match s.kind with | none => "" | some k => k.symbol.toString)

/-! ## 桁の並び -/

/-- `n` の、基数 `b` の桁の並び（上の桁から） -/
def digits (b n : Nat) : List Nat :=
  if _h : n < b ∨ b < 2 then [n] else digits b (n / b) ++ [n % b]
termination_by n
decreasing_by exact Nat.div_lt_self (by omega) (by omega)

/-- 桁の並びの表す値 -/
def value (b : Nat) (ds : List Nat) : Nat := ds.foldl (fun a d => a * b + d) 0

/-- 桁の並びは、元の値を表す -/
theorem value_digits (b n : Nat) : value b (digits b n) = n := by
  induction n using Nat.strongRecOn with
  | ind n ih =>
    unfold digits
    split
    · simp [value]
    · rename_i h
      have hlt : n / b < n := Nat.div_lt_self (by omega) (by omega)
      have := ih (n / b) hlt
      unfold value at this ⊢
      rw [List.foldl_append, this]
      simpa using Nat.div_add_mod' n b

/-- どの桁も、基数より小さい -/
theorem digits_lt (b n : Nat) (hb : 2 ≤ b) : ∀ d ∈ digits b n, d < b := by
  induction n using Nat.strongRecOn with
  | ind n ih =>
    unfold digits
    split
    · intro d hd; simp at hd; omega
    · rename_i h
      intro d hd
      rcases List.mem_append.mp hd with hd | hd
      · exact ih (n / b) (Nat.div_lt_self (by omega) (by omega)) d hd
      · simp at hd; subst hd; exact Nat.mod_lt _ (by omega)

witness digits_lt 10 5 (by decide) 5 (by simp [digits])

/-- 1つの桁の文字 -/
def digitChar (upper : Bool) (d : Nat) : Char :=
  if d < 10 then Char.ofNat (48 + d) else Char.ofNat ((if upper then 65 else 97) + d - 10)

/-- 基数 `b` の表記 -/
def radix (upper : Bool) (b n : Nat) : String := String.ofList ((digits b n).map (digitChar upper))

/-- 10進の表記 -/
def decimal (n : Nat) : String := radix false 10 n

/-! ## 幅と整列 -/

/-- 文字 `c` を `n` 個つないだ文字列 -/
def fillOf (c : Char) (n : Nat) : String := String.ofList (List.replicate n c)

/-- 符号と本体を、指定の幅にする（`numeric` は、整列を書かないときに右詰めにするか） -/
def pad (s : Spec) (numeric : Bool) (sign body : String) : String :=
  let gap := s.width - (Text.len sign + Text.len body)
  match s.align with
  | some (c, .left) => sign ++ body ++ fillOf c gap
  | some (c, .right) => fillOf c gap ++ sign ++ body
  | some (c, .center) => fillOf c (gap / 2) ++ sign ++ body ++ fillOf c (gap - gap / 2)
  | none =>
    if s.zero then sign ++ fillOf '0' gap ++ body
    else if numeric then fillOf ' ' gap ++ sign ++ body
    else sign ++ body ++ fillOf ' ' gap

theorem len_append (a b : String) : Text.len (a ++ b) = Text.len a + Text.len b := by
  simp [Text.len, Text.codepoints]

theorem len_fillOf (c : Char) (n : Nat) : Text.len (fillOf c n) = n := by
  simp [Text.len, Text.codepoints, fillOf]

/-- 幅を付けた結果の長さは、指定の幅と、元の長さの大きいほうである -/
theorem len_pad (s : Spec) (numeric : Bool) (sign body : String) :
    Text.len (pad s numeric sign body) = max s.width (Text.len sign + Text.len body) := by
  unfold pad
  simp only
  split
  · simp only [len_append, len_fillOf]; omega
  · simp only [len_append, len_fillOf]; omega
  · simp only [len_append, len_fillOf]; omega
  · split
    · simp only [len_append, len_fillOf]; omega
    · split <;> simp only [len_append, len_fillOf] <;> omega

/-! ## 整数 -/

/-- 整数の値の文字列（`bits` は、基数つきの表記で負の値を2の補数にする幅） -/
def int (s : Spec) (bits : Nat) (v : Int) : String :=
  let word := (v % (2 ^ bits : Nat)).toNat
  match s.kind with
  | some .hex => pad s true "" (radix false 16 word)
  | some .hexUpper => pad s true "" (radix true 16 word)
  | some .binary => pad s true "" (radix false 2 word)
  | some .octal => pad s true "" (radix false 8 word)
  | some .char => pad s true "" (Char.ofNat word).toString
  | _ => pad s true (if v < 0 then "-" else "") (decimal v.natAbs)

/-- 基数つきの表記の幅（`printf` と同じく、32ビットより狭い型は、32ビットに広げてから書く） -/
def radixBits (width : Nat) : Nat := if width ≤ 32 then 32 else 64

/-! ## 浮動小数 -/

/-- `num / den` に最も近い整数（同じ近さなら偶数） -/
def nearest (num den : Nat) : Nat :=
  let q := num / den
  let r := num % den
  if 2 * r > den || (2 * r == den && q % 2 == 1) then q + 1 else q

/-- `nearest` と元の値の差は、`1/2` 以下である -/
theorem nearest_close (num den : Nat) (h : 0 < den) :
    2 * num ≤ 2 * (nearest num den * den) + den ∧ 2 * (nearest num den * den) ≤ 2 * num + den := by
  have hd := Nat.div_add_mod' num den
  have hr := Nat.mod_lt num h
  unfold nearest
  simp only
  split
  · rename_i hc
    simp only [Bool.or_eq_true, decide_eq_true_eq, Bool.and_eq_true, beq_iff_eq] at hc
    rw [Nat.add_mul]
    omega
  · rename_i hc
    simp only [Bool.or_eq_true, decide_eq_true_eq, Bool.and_eq_true, beq_iff_eq, not_or, not_and] at hc
    omega

witness nearest_close 1 2 (by decide)

/-- 小数点以下が `p` 桁の表記 -/
def fixed (num den p : Nat) : String :=
  let ds := decimal (nearest (num * 10 ^ p) den)
  let ds := fillOf '0' (p + 1 - Text.len ds) ++ ds
  let whole := Text.len ds - p
  (ds.take whole).toString ++ (if p == 0 then "" else "." ++ (ds.drop whole).toString)

/-- `n * 10^i ≥ den` となる最小の `i` に、`k` を足した数 -/
def raise (den : Nat) : Nat → Nat → Nat → Nat
  | 0, k, _ => k
  | fuel + 1, k, n => if n ≥ den then k else raise den fuel (k + 1) (n * 10)

/-- `10^e ≤ num / den < 10^(e+1)` となる `e`（`num > 0`） -/
def exponent (num den : Nat) : Int :=
  if num ≥ den then ((digits 10 (num / den)).length : Int) - 1 else 0 - (raise den (Nat.log2 den + 1) 0 num : Nat)

/-- 有効桁が `p` 桁になるように丸めた、桁の並びの値と、先頭の桁の指数 -/
def rounded (num den p : Nat) : Nat × Int :=
  if num == 0 then (0, 0) else
  let e := exponent num den
  let shift : Int := (p : Int) - 1 - e
  let n := if shift ≥ 0 then nearest (num * 10 ^ shift.toNat) den else nearest num (den * 10 ^ (-shift).toNat)
  if n ≥ 10 ^ p then (n / 10, e + 1) else (n, e)

/-- 科学記法（小数点以下が `p` 桁） -/
def scientific (num den p : Nat) : String :=
  let (n, e) := rounded num den (p + 1)
  let ds := decimal n
  let ds := ds ++ fillOf '0' (p + 1 - Text.len ds)
  let es := decimal e.natAbs
  (ds.take 1).toString ++ (if p == 0 then "" else "." ++ (ds.drop 1).toString) ++ "e" ++ (if e < 0 then "-" else "+") ++ fillOf '0' (2 - Text.len es) ++ es

/-- 値 `n * 10^e` のビット列 -/
def bitsOf (f : Float.Format) (n : Nat) (e : Int) : Nat :=
  if e ≥ 0 then Float.ofRat f ((n * 10 ^ e.toNat : Nat) : Int) 1 false else Float.ofRat f (n : Int) (10 ^ (-e).toNat) false

/-- 元の値に戻る、最も少ない桁数の、桁の並びの値と、桁数と、先頭の桁の指数（`bits` は正の値） -/
def shortest (f : Float.Format) (bits num den : Nat) : Nat × Nat × Int :=
  let rec go (fuel p : Nat) : Nat × Nat × Int := match fuel with
    | 0 => let (n, e) := rounded num den p; (n, p, e)
    | fuel + 1 => let (n, e) := rounded num den p; if bitsOf f n (e - ((p : Int) - 1)) == bits then (n, p, e) else go fuel (p + 1)
  go (if f.fw < 30 then 8 else 16) 1

/-- 精度を指定しない、正の値の表記 -/
def plainText (f : Float.Format) (bits num den : Nat) : String :=
  let (n, k, e) := shortest f bits num den
  let ds := decimal n
  -- 小数点の位置（先頭の桁から数える）
  let point := e + 1
  if point > 21 || point ≤ -6 then
    (ds.take 1).toString ++ (if k == 1 then "" else "." ++ (ds.drop 1).toString) ++ "e" ++ (if e < 0 then "-" else "+") ++ decimal e.natAbs
  else if point ≤ 0 then "0." ++ fillOf '0' (-point).toNat ++ ds
  else if (k : Int) ≤ point then ds ++ fillOf '0' (point.toNat - k)
  else (ds.take point.toNat).toString ++ "." ++ (ds.drop point.toNat).toString

/-- 浮動小数の値の文字列（文書から1つに決まらなければ `none`） -/
def float (s : Spec) (f : Float.Format) (bits : Nat) : Option String :=
  match Float.decode f bits with
  | .nan => if s.zero then none else some (pad s true "" "nan")
  | .inf neg => if s.zero then none else some (pad s true (if neg then "-" else "") "inf")
  | .fin neg m e =>
    let (num, den) := Float.toRat false m e
    let num := num.natAbs
    let sign := if neg && m != 0 then "-" else ""
    if neg && m == 0 && (s.kind.isSome || s.prec.isSome) then none else
    match s.kind, s.prec with
    | some .scientific, p => some (pad s true sign (scientific num den (p.getD 6)))
    | _, some p => some (pad s true sign (fixed num den p))
    | _, none =>
      let short := if m == 0 then "0" else plainText f (bits % 2 ^ (f.ew + f.fw)) num den
      if den == 1 && num < 10 ^ 15 && short != decimal num then none else some (pad s true sign short)

/-! ## 文字列 -/

/-- 文字列、`bool`、`char` の値の文字列（幅だけの指定での整列は、文書に無いので、`none` にする） -/
def text (s : Spec) (v : String) : Option String :=
  if s.width > 0 && s.align.isNone then none else some (pad s false "" v)

end CmVerify.Spec.Format
