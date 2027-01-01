import CmVerify.Item
import CmVerify.Spec.Upcast

/-!
# CM-CONV-09 の、変換元の構造体とインターフェース

検査が使うインターフェース、構造体、補助の関数の宣言を、表から作る。

- インターフェース `Probe` は、型ごとに違う値を返す `tag()`、番号で選んだフィールドを読む `read(i)`、番号で選んだフィールドへ書く `put(i, v)` を持つ
  - インターフェース値を通した呼び出しの引数と戻り値は、整数だけにする（値渡しの構造体や、16バイトを超える構造体の戻り値は、別の不具合に当たる）
  - `string` のフィールドは、`read` が文字の並びから求めた整数（`h = h * 31 + 文字`）で読み、`put` が整数の10進の表記を書く
- 構造体は、フィールドの個数と大きさを変えて用意する
  - `One`（`tiny` が1つ。1バイト）、`Word`（`long` が1つ。8バイト）、`Duo`（`int` と `long`。16バイト）、`Tri`（`long` が3つ。24バイト）、`Mix`（`short`、`int[3]`、`string`、`ulong`）
  - `Low`（`long` が2つ。16バイト）は、今のコンパイラで変換が入らない場所の検査だけに使う
- 変数の最初の値と、変数へ直接書く値は、フィールドの幅いっぱいを使う値にする（複製が幅の一部しか写さない誤りを見つける）
  - `Low` だけは、小さい値にする（変換されなかった値のバイトが `data` と `vtable` の組として読まれても、必ず同じ場所で止まるようにするため）
- 2つ目のインターフェース `Alt` は、`Duo` と `Tri` だけが実装する（どのインターフェースへ変換したかで、呼ばれるメソッドが決まることを確かめる）
-/

namespace CmVerify.Items.Cm.Conv09

open CmVerify.Gen
open CmVerify.Spec

/-- 文字列が、もう1つの文字列を含むかどうか -/
def hasText (s part : String) : Bool := (s.splitOn part).length > 1

/-- 番号で選ぶ位置の型 -/
inductive SlotTy where
  | tiny
  | short
  | int
  | long
  | ulong
  | string
  deriving Repr, BEq, DecidableEq, Inhabited

/-- `read` と `put` が番号で選ぶ、構造体の中の1つの位置 -/
structure Slot where
  /-- 位置の型 -/
  ty : SlotTy
  /-- 変数を表す式の後ろに付けて、この位置を表す式にする語（`.a`、`.xs[0]`） -/
  path : String
  /-- 変数の最初の値と、直接書く値に掛ける数（幅いっぱいを使う値にする） -/
  factor : Int
  deriving Repr, BEq, Inhabited

/-- `string` の位置を `read` で読んだ値（文字の並びから求めた整数） -/
def textHash (s : String) : Int := s.toUTF8.foldl (fun h b => h * 31 + (b.toNat : Int)) 0

-- `read` の中の計算と同じ値になる（`"abc"` は `97 * 31 * 31 + 98 * 31 + 99`）
#guard textHash "abc" == 96354 && textHash "" == 0 && textHash "14" == 49 * 31 + 52

/-- 変換元の構造体 -/
structure Kind where
  /-- 型の名前 -/
  name : String
  /-- 検査の名前に使う語 -/
  word : String
  /-- `Probe` の `tag()` が返す値 -/
  tag : Nat
  /-- `Alt` を実装しているときの、`mark()` が返す値 -/
  mark : Option Nat := none
  /-- 構造体の宣言の中身 -/
  fields : String
  /-- 構造体リテラルのひな形（`@0`、`@1` … が、位置ごとの値になる） -/
  literal : String
  /-- 番号で選ぶ位置 -/
  slots : List Slot
  deriving Repr, Inhabited

namespace Kind

/-- 位置の数 -/
def size (k : Kind) : Nat := k.slots.length

/-- 世代 `g` の、幅いっぱいを使う値（変数の最初の値と、直接書く値） -/
def wide (k : Kind) (g : Nat) : List Int := k.slots.mapIdx fun i s => s.factor * ((10 * g + i : Nat) : Int)

/-- `j` 番目に宣言した変数の最初の値 -/
def vals (k : Kind) (j : Nat) : List Int := k.wide (j + 1)

/-- 世代 `g` の、インターフェース値を通して書く値（`put(i, 10 * g + i)`） -/
def poked (k : Kind) (g : Nat) : List Int := (List.range k.size).map fun i => ((10 * g + i : Nat) : Int)

/-- 値の並びを書いた構造体リテラル（型の名前なし） -/
def litOf (k : Kind) (vals : List Int) : String :=
  vals.zipIdx.foldl (fun acc (v, i) => acc.replace s!"@{i}" (toString v)) k.literal

/-- `j` 番目に宣言した変数の、最初の値の構造体リテラル（型の名前なし） -/
def lit (k : Kind) (j : Nat) : String := k.litOf (k.vals j)

/-- `j` 番目に宣言した変数の、最初の値の構造体リテラル（型の名前つき） -/
def tlit (k : Kind) (j : Nat) : String := k.name ++ k.lit j

/-- 変数 `lv` の全ての位置へ、値を直接書く文 -/
def writeStmts (k : Kind) (lv : String) (vals : List Int) : List String :=
  (k.slots.zip vals).map fun (s, v) =>
    match s.ty with
    | .tiny => s!"{lv}{s.path} = {v} as tiny;"
    | .short => s!"{lv}{s.path} = {v} as short;"
    | .int => s!"{lv}{s.path} = {v};"
    | .long => s!"{lv}{s.path} = {v} as long;"
    | .ulong => s!"{lv}{s.path} = {v} as ulong;"
    | .string => s!"{lv}{s.path} = \"{v}\";"

/-- インターフェース値を通して読んだ1つの位置の表記 -/
def seen (s : Slot) (v : Int) : String :=
  match s.ty with
  | .string => toString (textHash (toString v))
  | _ => toString v

/-- インターフェース値を通して読んだ行（`cv_face` と `cv_pface` の出力） -/
def faceText (k : Kind) (vals : List Int) : String :=
  s!"{k.tag}:" ++ String.join ((k.slots.zip vals).map fun (s, v) => " " ++ seen s v)

/-- 変数を直接読んだ行（`cv_show_<語>` の出力） -/
def showText (vals : List Int) : String := " ".intercalate (vals.map toString)

/-- `Alt` を通して読んだ行（`cv_aface` と `cv_paface` の出力） -/
def altText (k : Kind) (vals : List Int) : String :=
  s!"{k.mark.getD 0}: {vals.foldl (· + ·) 0}"

/-- 変数を直接読んだ行を返すCmの式 -/
def showCall (k : Kind) (lv : String) : String := s!"cv_show_{k.word}({lv})"

/-- `read` の中の、1つの位置を読む文 -/
def readStmt (s : Slot) : String :=
  match s.ty with
  | .string =>
    "long h = 0; int n = self" ++ s.path ++ ".len(); for (int q = 0; q < n; q++) { h = h * 31 + (self" ++ s.path ++
      "[q] as long); } return h;"
  | _ => s!"return self{s.path} as long;"

/-- `put` の中の、1つの位置へ書く文 -/
def putStmt (s : Slot) : String :=
  match s.ty with
  | .tiny => s!"self{s.path} = v as tiny;"
  | .short => s!"self{s.path} = v as short;"
  | .int => s!"self{s.path} = v as int;"
  | .long => s!"self{s.path} = v;"
  | .ulong => s!"self{s.path} = v as ulong;"
  | .string => "self" ++ s.path ++ " = \"{v}\";"

/-- 構造体の宣言と、`Probe` の実装と、変数を直接読む関数 -/
def decls (k : Kind) : List String :=
  let reads := k.slots.zipIdx.map fun (s, i) =>
    if i + 1 == k.size then s!"        {readStmt s}" else s!"        if (i == {i}) \{ {readStmt s} }"
  let puts := k.slots.zipIdx.map fun (s, i) => s!"        if (i == {i}) \{ {putStmt s} }"
  let shown := " ".intercalate (k.slots.map fun s => "{v" ++ s.path ++ "}")
  [ s!"struct {k.name} \{ {k.fields} }",
    "\n".intercalate (
      [s!"impl {k.name} for Probe \{", s!"    int tag() \{ return {k.tag}; }", "    long read(int i) {"] ++ reads ++
      ["    }", "    void put(int i, long v) {"] ++ puts ++ ["    }", "}"]),
    s!"string cv_show_{k.word}({k.name} v) \{ return \"{shown}\"; }" ]

/-- `Alt` の実装（`total()` は全ての位置の和、`shift(v)` は最後の位置へ `v` を足す） -/
def altDecls (k : Kind) : List String :=
  match k.mark, k.slots.getLast? with
  | some m, some last =>
    let total := " + ".intercalate (k.slots.map fun s => s!"(self{s.path} as long)")
    [ "\n".intercalate
        [ s!"impl {k.name} for Alt \{",
          s!"    int mark() \{ return {m}; }",
          s!"    long total() \{ return {total}; }",
          s!"    void shift(long v) \{ self{last.path} = self{last.path} + v; }",
          "}" ] ]
  | _, _ => []

end Kind

/-- フィールドが1つの構造体（1バイト） -/
def kOne : Kind :=
  { name := "One", word := "one", tag := 1
    fields := "tiny a;"
    literal := "{a: @0 as tiny}"
    slots := [{ ty := .tiny, path := ".a", factor := 1 }] }

/-- 8バイトの構造体 -/
def kWord : Kind :=
  { name := "Word", word := "word", tag := 2
    fields := "long a;"
    literal := "{a: @0}"
    slots := [{ ty := .long, path := ".a", factor := 4294967311 }] }

/-- 16バイトの構造体 -/
def kDuo : Kind :=
  { name := "Duo", word := "duo", tag := 3, mark := some 33
    fields := "int a; long b;"
    literal := "{a: @0, b: @1}"
    slots := [{ ty := .int, path := ".a", factor := 16777259 }, { ty := .long, path := ".b", factor := 4294967311 }] }

/-- 16バイトを超える構造体（24バイト） -/
def kTri : Kind :=
  { name := "Tri", word := "tri", tag := 4, mark := some 44
    fields := "long a; long b; long c;"
    literal := "{a: @0, b: @1, c: @2}"
    slots := [{ ty := .long, path := ".a", factor := 4294967311 }, { ty := .long, path := ".b", factor := 4294967311 },
              { ty := .long, path := ".c", factor := 4294967311 }] }

/-- 配列と `string` のフィールドを持つ構造体 -/
def kMix : Kind :=
  { name := "Mix", word := "mix", tag := 5
    fields := "short a; int[3] xs; string s; ulong z;"
    literal := "{a: @0 as short, xs: [@1, @2, @3], s: \"@4\", z: @5 as ulong}"
    slots := [{ ty := .short, path := ".a", factor := 257 }, { ty := .int, path := ".xs[0]", factor := 16777259 },
              { ty := .int, path := ".xs[1]", factor := 16777259 }, { ty := .int, path := ".xs[2]", factor := 16777259 },
              { ty := .string, path := ".s", factor := 1 }, { ty := .ulong, path := ".z", factor := 4294967311 }] }

/-- 今のコンパイラで変換が入らない場所の検査に使う構造体（16バイト。値は小さい数だけにする） -/
def kLow : Kind :=
  { name := "Low", word := "low", tag := 6
    fields := "long a; long b;"
    literal := "{a: @0, b: @1}"
    slots := [{ ty := .long, path := ".a", factor := 1 }, { ty := .long, path := ".b", factor := 1 }] }

namespace Kind

/-- 全ての構造体（`Low` を除く） -/
def all : List Kind := [kOne, kWord, kDuo, kTri, kMix]

/-- 少数の構造体（16バイトと、16バイトを超えるもの） -/
def few : List Kind := [kDuo, kTri]

/-- 名前から構造体を引く -/
def byName (name : String) : Option Kind := (all ++ [kLow]).find? (·.name == name)

end Kind

/-- インターフェース `Probe` の宣言 -/
def probeDecl : String :=
  "\n".intercalate
    [ "interface Probe {", "    int tag();", "    long read(int i);", "    void put(int i, long v);", "}" ]

/-- インターフェース `Alt` の宣言（メソッドの名前は、`Probe` と重ならないようにする） -/
def altDecl : String :=
  "\n".intercalate
    [ "interface Alt {", "    int mark();", "    long total();", "    void shift(long v);", "}" ]

/-- インターフェース値とそのポインタを、引数で受け取って読み書きする補助の関数 -/
def helperDecls : List String :=
  [ "\n".intercalate
      [ "string cv_face(Probe k, int n) {",
        "    string line = \"{k.tag()}:\";",
        "    for (int i = 0; i < n; i++) { long x = k.read(i); line = line + \" {x}\"; }",
        "    return line;",
        "}" ],
    "\n".intercalate
      [ "string cv_pface(Probe* k, int n) {",
        "    string line = \"{k->tag()}:\";",
        "    for (int i = 0; i < n; i++) { long x = k->read(i); line = line + \" {x}\"; }",
        "    return line;",
        "}" ],
    "void cv_poke(Probe k, int n, long base) { for (int i = 0; i < n; i++) { long v = base + (i as long); k.put(i, v); } }",
    "void cv_ppoke(Probe* k, int n, long base) { for (int i = 0; i < n; i++) { long v = base + (i as long); k->put(i, v); } }",
    "\n".intercalate
      [ "string cv_touch(Probe k, int n, long base) {",
        "    string before = cv_face(k, n);",
        "    cv_poke(k, n, base);",
        "    return before + \" > \" + cv_face(k, n);",
        "}" ],
    "\n".intercalate
      [ "string cv_ptouch(Probe* k, int n, long base) {",
        "    string before = cv_pface(k, n);",
        "    cv_ppoke(k, n, base);",
        "    return before + \" > \" + cv_pface(k, n);",
        "}" ] ]

/-- `Alt` の値とそのポインタを、引数で受け取って読み書きする補助の関数 -/
def altHelperDecls : List String :=
  [ "string cv_aface(Alt k) { return \"{k.mark()}: {k.total()}\"; }",
    "string cv_paface(Alt* k) { return \"{k->mark()}: {k->total()}\"; }",
    "void cv_nudge(Alt k, long v) { k.shift(v); }",
    "void cv_pnudge(Alt* k, long v) { k->shift(v); }" ]

-- 値は、位置の型の範囲に収まる（世代は12まで。`tiny` は127、`short` は32767、`int` は2147483647まで）
#guard (Kind.all ++ [kLow]).all fun k =>
  (List.range 13).all fun g =>
    ((k.slots.zip (k.wide g)).all fun (s, v) =>
      match s.ty with
      | .tiny => v ≤ 127
      | .short => v ≤ 32767
      | .int => v ≤ 2147483647
      | _ => v ≤ 9223372036854775807) &&
    (k.poked g).all (· ≤ 127)
-- 世代と位置が違えば、値は違う（書き込みが届かなかったときに、必ず出力が変わる）
#guard (Kind.all ++ [kLow]).all fun k =>
  let xs := (List.range 13).flatMap fun g => (k.wide g).zipIdx ++ (k.poked g).zipIdx
  (List.range k.size).all fun i =>
    let col := (xs.filter (·.2 == i)).map (·.1)
    (List.range 13).all fun g => (k.wide g)[i]? != (k.wide (g + 1))[i]? && (k.poked g)[i]? != (k.poked (g + 1))[i]? &&
      col.length == 26
-- `long` と `ulong` の位置の、幅いっぱいを使う値は、32ビットに収まらない（`Low` を除く）
#guard Kind.all.all fun k =>
  (k.slots.zip (k.wide 1)).all fun (s, v) => (s.ty != .long && s.ty != .ulong) || v > 4294967295
-- `Low` の値は、小さい数だけである
#guard (List.range 13).all fun g => (kLow.wide g).all (· < 200)
-- 構造体の名前と、検査の名前に使う語と、`tag()` の値は、重ならない
#guard
  let ks := Kind.all ++ [kLow]
  (dedup (ks.map (·.name))).length == ks.length && (dedup (ks.map (·.word))).length == ks.length &&
    (dedup (ks.map (·.tag))).length == ks.length

end CmVerify.Items.Cm.Conv09
