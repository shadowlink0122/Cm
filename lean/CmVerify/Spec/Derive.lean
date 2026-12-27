import CmVerify.Spec.Float
import CmVerify.Spec.Text

/-!
# 自動実装（`with` と `#[derive(...)]`）の意味論

構造体の値を木で表し、自動で作られる `Eq`、`Ord`、`Hash`、`Debug`、`Display` の結果を、木の形に沿って定める。
`Clone` の複製は、元と同じ値なので、この定義では関数にしない。

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/advanced/with-keyword.md`
  - 「Eq - 等価比較」（全フィールドの比較。`!=` は `==` から導く。ネストした構造体は再帰的に、固定長配列は要素ごとに、スライスは長さと要素で、ユニオンはタグとペイロードで比べる）
  - 「Ord - 順序比較」（「比較はフィールド宣言順の辞書式順序です。」`a > b` は `b < a`、`a <= b` は `!(b < a)`、`a >= b` は `!(a < b)`）
  - 「Hash - ハッシュ計算」（「フィールド値のFNV-1a混合」「ネスト構造体フィールドは各構造体の `hash()` を再帰的に呼び出して混合されます。」）
  - 「Debug / Display - 文字列化」（`User { id: 7, name: cm }` と `(7, cm)`）
  - 「フィールド型の対応範囲」（対応の表。「値enumフィールドはint意味論で扱われ、Debug/Displayでは数値（例: `c: 5`）として整形されます。」）
- `docs/archive/v0.17.0/interfaces-derive/derive-as-source-expansion.md`（`Hash` の基数 `0x811c9dc5` と素数 `16777619`。整数、`bool`、`char` は `as int` で混ぜ、ネスト構造体は `hash()` の結果を混ぜ、固定長配列は要素を順に混ぜる）
- `docs/architecture/codegen/interfaces/derive-with.md`（`Debug` は、ネストした構造体を、その型の `debug` で文字列にする）
- `docs/tutorials/ja/basics/operators.md`（文字列の順序はコードポイント順である）
- `docs/design/CANONICAL_SPEC.md` の10.8節（`char` は符号なし8ビットである）

仕様に明記が無く、次のように決めた（人が確認する点）。

- `bool` の順序は、`false` が `true` より前である（`as int` の値の順）
- 値だけのenumの順序は、`int` の値の順である
- 浮動小数の順序は、スカラーの `<` と同じである（`NaN` を含む組は、結果を定めない）
- `Debug` と `Display` の数値、`bool`、`char` の表記は、文字列の補間と同じである
- ジェネリック構造体の `Debug` の名前は、型引数を付けない構造体の名前である
-/

namespace CmVerify.Spec.Derive

/-- 自動実装できるインターフェース（印だけの `Copy` と、`js` と `web` だけの `Css` を除く） -/
inductive Trait where
  | eq | ord | clone | hash | debug | display
  deriving Repr, DecidableEq, Inhabited

namespace Trait

/-- Cmのソースでの名前 -/
def name : Trait → String
  | .eq => "Eq" | .ord => "Ord" | .clone => "Clone" | .hash => "Hash" | .debug => "Debug" | .display => "Display"

def all : List Trait := [.eq, .ord, .clone, .hash, .debug, .display]

end Trait

/-- フィールドの型の種類（「フィールド型の対応範囲」の表の行） -/
inductive FieldTy where
  /-- 整数、`bool`、`char` -/
  | integral
  | real
  | text
  | record
  /-- 値だけのenum -/
  | names
  /-- 固定長の1次元配列（要素数を名前付きの定数で書いたかどうかと、要素の型） -/
  | array (named : Bool) (elem : FieldTy)
  | union
  | slice
  /-- 多次元配列 -/
  | grid
  /-- ペイロード付きenum -/
  | tagged
  deriving Repr, DecidableEq, Inhabited

/-- フィールドの型 `t` を持つ構造体に、`d` を自動実装できるかどうか（表の✅） -/
def derivable (d : Trait) (t : FieldTy) : Bool :=
  match d, t with
  | .clone, _ => true
  | _, .grid | _, .tagged => false
  | .eq, _ => true
  | _, .integral | _, .record | _, .names => true
  | .hash, .array named elem => !named && elem == .integral
  | .hash, _ => false
  | _, .real | _, .text => true
  | _, _ => false

/-- フィールドの値 -/
inductive Value where
  /-- 整数と `char`（値の、型の幅のビット列だけが意味を持つ） -/
  | int (t : IntTy) (v : Int)
  | bool (b : Bool)
  | real (f : Float.Format) (bits : Nat)
  | text (s : String)
  /-- 値だけのenum（バリアントの番号） -/
  | names (v : Int)
  /-- 構造体（名前、フィールドの名前、フィールドの値） -/
  | record (name : String) (labels : List String) (fields : List Value)
  | array (elems : List Value)
  | slice (elems : List Value)
  /-- ユニオン（変種の番号と、値） -/
  | union (tag : Nat) (v : Value)
  deriving Repr, Inhabited

/-- 整数の値の、型の幅のビット列 -/
def bits (t : IntTy) (v : Int) : BitVec t.width := BitVec.ofInt t.width v

/-! ## Eq -/

mutual

/-- `a == b`（型の違う値どうしは比べることが無いので、`none`） -/
def eq : Value → Value → Option Bool
  | .int t a, .int u b => if t = u then some (bits t a == bits t b) else none
  | .bool a, .bool b => some (a == b)
  | .real f a, .real g b => if f == g then some (Float.eq f a b) else none
  | .text a, .text b => some (Text.eq a b)
  | .names a, .names b => some (BitVec.ofInt 32 a == BitVec.ofInt 32 b)
  | .record _ _ xs, .record _ _ ys => eqs xs ys
  | .array xs, .array ys => eqs xs ys
  | .slice xs, .slice ys => if xs.length = ys.length then eqs xs ys else some false
  | .union i a, .union j b => if i = j then eq a b else some false
  | _, _ => none

/-- 対応する位置の値が、全て等しいかどうか -/
def eqs : List Value → List Value → Option Bool
  | [], [] => some true
  | x :: xs, y :: ys => (eq x y).bind fun p => (eqs xs ys).map (p && ·)
  | _, _ => none

end

/-- `a != b` -/
def ne (a b : Value) : Option Bool := (eq a b).map (!·)

/-! ## Ord -/

/-- ビット列の順序 -/
def ordBits (signed : Bool) (a b : BitVec w) : Ordering :=
  if Int.cmp .lt signed a b then .lt else if Int.cmp .lt signed b a then .gt else .eq

/-- 文字列の順序 -/
def ordText (a b : String) : Ordering :=
  if Text.lt a b then .lt else if Text.lt b a then .gt else .eq

mutual

/-- 2つの値の順序（定めていなければ `none`） -/
def order : Value → Value → Option Ordering
  | .int t a, .int u b => if t = u then some (ordBits t.signed (bits t a) (bits t b)) else none
  | .bool a, .bool b => some (ordBits false (Int.ofBool 1 a) (Int.ofBool 1 b))
  | .real f a, .real g b => if f == g then Float.cmp f a b else none
  | .text a, .text b => some (ordText a b)
  | .names a, .names b => some (ordBits true (BitVec.ofInt 32 a) (BitVec.ofInt 32 b))
  | .record _ _ xs, .record _ _ ys => orders xs ys
  | _, _ => none

/-- フィールドの並びの、辞書式の順序 -/
def orders : List Value → List Value → Option Ordering
  | [], [] => some .eq
  | x :: xs, y :: ys => (order x y).bind fun o => if o = .eq then orders xs ys else some o
  | _, _ => none

end

/-- `a < b` -/
def lt (a b : Value) : Option Bool := (order a b).map (· == .lt)
/-- `a > b` -/
def gt (a b : Value) : Option Bool := lt b a
/-- `a <= b` -/
def le (a b : Value) : Option Bool := (lt b a).map (!·)
/-- `a >= b` -/
def ge (a b : Value) : Option Bool := (lt a b).map (!·)

/-- 比較の演算子の結果 -/
def cmp (op : CmpOp) (a b : Value) : Option Bool :=
  match op with
  | .eq => eq a b | .ne => ne a b | .lt => lt a b | .le => le a b | .gt => gt a b | .ge => ge a b

/-! ## Hash -/

/-- 混合の始めの値 -/
def basis : BitVec 32 := 0x811c9dc5#32

/-- 1つの値を混ぜる -/
def mix (h v : BitVec 32) : BitVec 32 := (h ^^^ v) * 16777619#32

mutual

/-- フィールドの値を `h` に混ぜる（混ぜ方が無い型なら `none`） -/
def mixField (h : BitVec 32) : Value → Option (BitVec 32)
  | .int t v => some (mix h (Int.cast t.signed 32 (bits t v)))
  | .bool b => some (mix h (Int.ofBool 32 b))
  | .names v => some (mix h (BitVec.ofInt 32 v))
  | .record _ _ fs => (mixFields basis fs).map (mix h)
  | .array xs => mixFields h xs
  | _ => none

/-- 並びを、前から順に混ぜる -/
def mixFields (h : BitVec 32) : List Value → Option (BitVec 32)
  | [] => some h
  | x :: xs => (mixField h x).bind fun h => mixFields h xs

end

/-- 構造体の `hash()` -/
def hash : Value → Option (BitVec 32)
  | .record _ _ fs => mixFields basis fs
  | _ => none

/-! ## Debug と Display -/

/-- 文字列の補間での表記（構造体でない値） -/
def scalarText : Value → Option String
  | .int .char v => some (String.singleton (Char.ofNat (bits .char v).toNat))
  | .int t v => some (Int.format t.signed (bits t v))
  | .bool b => some (toString b)
  | .text s => some s
  | .names v => some (toString v)
  | _ => none

mutual

/-- フィールドの `Debug` での表記（構造体なら `debug()`） -/
def debug : Value → Option String
  | .record name labels fs => (debugs labels fs).map fun ts => s!"{name} \{ {", ".intercalate ts} }"
  | v => scalarText v

def debugs : List String → List Value → Option (List String)
  | [], [] => some []
  | l :: ls, x :: xs => (debug x).bind fun t => (debugs ls xs).map (s!"{l}: {t}" :: ·)
  | _, _ => none

end

mutual

/-- フィールドの `Display` での表記（構造体なら `toString()`） -/
def display : Value → Option String
  | .record _ _ fs => (displays fs).map fun ts => s!"({", ".intercalate ts})"
  | v => scalarText v

def displays : List Value → Option (List String)
  | [] => some []
  | x :: xs => (display x).bind fun t => (displays xs).map (t :: ·)

end

end CmVerify.Spec.Derive
