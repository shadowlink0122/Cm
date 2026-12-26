import CmVerify.Items.Cm.Conv06.Values
import CmVerify.Str

/-!
# CM-CONV-06 の検査の形

使う場所ごとに、暗黙の変換を1つだけ行う関数（検査の関数）のひな形を書き、型の組と経路ごとに検査を作る。

- ひな形の中の目印（`@SRC`、`@DST`、`@VAL` など）を、型の名前や値の式に置き換える
- 実行時の経路では、変換する値を検査の関数の仮引数 `x` で受け取り、値の配列をループで回して呼ぶ
- 定数の経路では、値ごとに検査の関数を作り、変換する位置へ、型の決まった定数の式を直接書く
- `const` の経路では、検査の関数の中で `const` を宣言し、その名前を変換する位置へ書く
- 変換先に前から入っている値が結果に残らないことを確かめる形（`pre`）では、全てのビットが `0` の値と、全てのビットが立った値（浮動小数は符号のビット以外）を先に入れて、2回動かす
- 変換先の前後に置いた値（`11` と `22`）が変わらないことを確かめる形では、前後の値も同じ行に出力する
-/

namespace CmVerify.Items.Cm.Conv06

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Float

/-- 出力の1行の中の欄 -/
inductive Slot where
  /-- 変換の後の値 -/
  | res
  /-- 変換先の前に置いた値（`11`） -/
  | bef
  /-- 変換先の後ろに置いた値（`22`） -/
  | aft
  /-- 変換元の型の、もう1つの枝の値（`7`）を変換した値 -/
  | alt
  /-- 変換先の型の、もう1つの枝の値 -/
  | oth
  /-- 変換の後の値を、続けて型 `t` へ変換した値 -/
  | thenTo (t : NumTy)
  /-- 決まった表記 -/
  | lit (s : String)
  deriving Repr, BEq, Inhabited

/-- 変換を通す経路 -/
inductive Path where
  /-- 実行時の値（仮引数。値の配列をループで回して渡す） -/
  | run
  /-- 型の決まった定数の式を、変換する位置へ直接書く -/
  | lit
  /-- `const` の名前を、変換する位置へ書く -/
  | const
  deriving Repr, BEq, Inhabited

/-- 組み合わせの名前の終わりに付ける語 -/
def Path.suffix : Path → String
  | .run => ""
  | .lit => "_lit"
  | .const => "_const"

/-- 検査の形 -/
structure Shape where
  /-- 組み合わせの名前の頭 -/
  tag : String
  /-- 使う場所の番号 -/
  place : String
  /-- 何を確かめる形か -/
  title : String
  /-- トップレベルの宣言のひな形 -/
  decls : List String := []
  /-- 検査の関数の本体のひな形 -/
  body : List String
  /-- 変換先へ、先に別の値を入れるかどうか -/
  pre : Bool := false
  /-- 先に入れた値を、変換の前に1行で出力するかどうか（先に入れる代入が、最適化で消えないようにする） -/
  preLine : Bool := false
  /-- 出力の1行の欄 -/
  out : List Slot := [.res]
  paths : List Path := [.run, .lit]
  /-- 型の違う枝を持つ形かどうか（倍精度を経由すると結果が変わる値を使わない） -/
  mixed : Bool := false
  /-- 複合代入の形かどうか（期待値は、`0` に右辺を足した値） -/
  compound : Bool := false
  deriving Inhabited

/-- ひな形の中の目印を置き換える -/
def replaceAll (pairs : List (String × String)) (t : String) : String :=
  pairs.foldl (fun acc (k, v) => acc.replace k v) t

/--
型の違う枝に書く、変換先の型の値。

- 変換先の方が広い整数の組では、変換元の型へ切り詰めてから変換先へ戻すと値が変わる値にする（結果の型を変換元の型にしてしまう誤りを見つける）
  - 変換先の幅の、符号付きの最大値より1小さい値を使う（変換先が符号なしでも、上位のビットが全て立った値にはしない。符号拡張で元の値に戻ってしまうからである）
- 幅が同じで、符号付きから符号なしへ変わる組では、変換元の型で表せない値にする
- それ以外の組では、両方の型で正確に表せる値にする（枝の値を共通の型へ揃えてから変換先へ変換する読み方でも、同じ値になる）
-/
def otherOf (s d : NumTy) : Num :=
  match s, d with
  | .int st, .int dt =>
    if dt.width > st.width then .int dt (2 ^ (dt.width - 1) - 2)
    else if dt.width == st.width && !dt.signed && st.signed then .int dt (dt.maxVal - 1)
    else .int dt 7
  | .flt _, .int dt => .int dt 7
  | .int _, .flt dt => .flt dt (ofRat dt.fmt 1 2 false)
  | .flt sf, .flt dt =>
    if dt.fmt.width > sf.fmt.width then .flt dt (ofRat dt.fmt 1 10 false) else .flt dt (ofRat dt.fmt 5 2 false)

#guard otherOf (.int .int) (.int .long) == .int .long 9223372036854775806
#guard otherOf (.int .long) (.int .int) == .int .int 7
#guard otherOf (.int .int) (.int .uint) == .int .uint 4294967294
#guard otherOf (.int .int) (.int .ulong) == .int .ulong 9223372036854775806
#guard otherOf (.int .uint) (.int .long) == .int .long 9223372036854775806
#guard otherOf (.int .short) (.int .int) == .int .int 2147483646
#guard otherOf (.int .uint) (.int .int) == .int .int 7
#guard otherOf (.int .int) (.flt .double) == .flt .double 0x3FE0000000000000
#guard otherOf (.flt .float) (.flt .double) == .flt .double 0x3FB999999999999A
#guard otherOf (.flt .double) (.flt .float) == .flt .float 0x40200000

/-- 変換先へ先に入れる値の式（全てのビットが `0` の値と、全てのビットが立った値。浮動小数は符号のビット以外が立った値） -/
def preValues (d : NumTy) : List String :=
  match d with
  | .int t => [(Num.int t 0).atom, (Num.int t (if t.signed then -1 else t.maxVal)).atom]
  | .flt t =>
    let st : IntTy := if t.fmt.width == 64 then .ulong else .uint
    [s!"{t.name}_of_bits({(Num.int st 0).atom})", s!"{t.name}_of_bits({(Num.int st (2 ^ (t.fmt.width - 1) - 1)).atom})"]

#guard preValues (.int .long) == ["(0 as long)", "((-1) as long)"]
#guard preValues (.int .utiny) == ["(0 as utiny)", "(255 as utiny)"]
#guard preValues (.flt .float) == ["float_of_bits((0 as uint))", "float_of_bits((2147483647 as uint))"]

/-- 型の組だけで決まる目印 -/
def typeMarks (s d : NumTy) : List (String × String) := [
  ("@PAIR", s!"{s.name}_{d.name}"), ("@SRC", s.name), ("@DST", d.name), ("@PRE", "pre"),
  ("@BEF", (small d 11).atom), ("@AFT", (small d 22).atom), ("@SHOW", d.showFn),
  ("@SZERO", (small s 0).atom), ("@ZERO", (small d 0).atom), ("@OTH", (otherOf s d).atom), ("@ALT", (small s 7).atom) ]

/-- 検査の関数1つ分の目印（`tag` は関数ごとに違う名前、`val` は変換する値の式） -/
def marks (s d : NumTy) (tag val : String) (param : Bool) : List (String × String) :=
  [ ("@CPARAM", if param then s!", {s.name} x" else ""), ("@CARG", if param then ", x" else ""),
    ("@PARAM", if param then s!"{s.name} x" else ""), ("@ARG", if param then "x" else ""),
    ("@VAL", val), ("@TAG", tag) ] ++ typeMarks s d

/-- 組み合わせの名前（`assign_int_long`、`assign_int_long_lit` の形） -/
def Shape.caseName (sh : Shape) (s d : NumTy) (p : Path) : String := s!"{sh.tag}_{s.name}_{d.name}{p.suffix}"

/-- 検査の関数の宣言（`tag` は関数ごとに違う名前） -/
def Shape.probe (sh : Shape) (s d : NumTy) (tag val : String) (param : Bool) (first : List String) : List String :=
  let ms := marks s d tag val param
  let params := (if param then [s!"{s.name} x"] else []) ++ (if sh.pre then [s!"{d.name} pre"] else [])
  let lines := first ++ sh.body.map (replaceAll ms)
  sh.decls.map (replaceAll ms) ++
    ["\n".intercalate ([s!"void p_{tag}({", ".intercalate params}) \{"] ++ lines.map (s!"    {·}") ++ ["}"])]

/-- 検査の関数を呼ぶ文（`pre` を使う形では、先に入れる値ごとに1回ずつ呼ぶ） -/
def Shape.calls (sh : Shape) (d : NumTy) (tag : String) (arg : Option String) : List String :=
  let pres := if sh.pre then (preValues d).map some else [none]
  pres.map fun p => s!"p_{tag}({", ".intercalate (arg.toList ++ p.toList)});"

/-- 複合代入で左辺に入る値（左辺は `0`。浮動小数では `0.0` に足すので、`-0.0` は `0.0` になる） -/
def compoundOutcome (d : NumTy) (o : Outcome) : Outcome :=
  match d, o with
  | .flt t, .val (.flt _ bits) => .val (.flt t (add t.fmt (zeroBits t.fmt false) bits))
  | _, o => o

#guard compoundOutcome (.flt .double) (.val (.flt .double 0x8000000000000000)) == .val (.flt .double 0)
#guard compoundOutcome (.flt .double) (.val (.flt .double 0xC008000000000000)) == .val (.flt .double 0xC008000000000000)
#guard compoundOutcome (.int .int) (.val (.int .int (-3))) == .val (.int .int (-3))

/-- 欄の期待値 -/
def Shape.cell (sh : Shape) (s d : NumTy) (x : Num) : Slot → Cell
  | .res =>
    let o := convert x d
    cellOf d (if sh.compound then compoundOutcome d o else o)
  | .bef => .ofNum (small d 11)
  | .aft => .ofNum (small d 22)
  | .alt => cellOf d (convert (small s 7) d)
  | .oth => .ofNum (otherOf s d)
  | .thenTo t =>
    match convert x d with
    | .val y => cellOf t (convert y t)
    | .unspec why => cellOf t (.unspec why)
  | .lit t => .exact t

/-- 変換先へ先に入れた値を出力した行に出るはずの欄（`preValues` と同じ順） -/
def preCells (d : NumTy) : List Cell :=
  match d with
  | .int t => [.exact "0", .exact (toString (if t.signed then (-1 : Int) else t.maxVal))]
  | .flt t => [.exact "0", .any "NaN（先に入れた値）" (readBits t.fmt (isNaN t.fmt))]

/-- 値1つについて、出力に出るはずの行（`pre` を使う形では、先に入れる値ごとに繰り返す） -/
def Shape.expect (sh : Shape) (s d : NumTy) (x : Num) : List Line :=
  let what := s!"{sh.tag} {s.name}->{d.name}({x.describe})"
  let line := lineOfCells (sh.out.map (sh.cell s d x)) what
  if sh.pre then
    (preCells d).flatMap fun c => (if sh.preLine then [lineOfCells [c] s!"{what} の前に入れた値"] else []) ++ [line]
  else [line]

/-- 検査が使う、浮動小数の値を受け渡す関数 -/
def helperDecls (sh : Shape) (s d : NumTy) : List String :=
  s.loadDecls ++ (if sh.pre then d.loadDecls else []) ++ d.showDecls

/-- 実行時の経路で使う値（型の違う枝を持つ形では、倍精度を経由すると結果が変わる値を除く） -/
def Shape.runValues (sh : Shape) (s d : NumTy) (level : Level) (seed : Nat) : List Num :=
  let all := runtimeValues s d level seed
  if sh.mixed then all.filter (!roundsTwice · d) else all

/-- 型の組と経路1つの検査 -/
def Shape.case (sh : Shape) (s d : NumTy) (p : Path) (level : Level) (seed : Nat) : ExecCase :=
  let base := s!"{sh.tag}_{s.name}_{d.name}"
  match p with
  | .run =>
    let xs := sh.runValues s d level seed
    let n := xs.length
    { name := sh.caseName s d p
      decls := helperDecls sh s d ++ sh.probe s d base "x" true []
      body := [
        s!"{s.storeTy}[{n}] xs = [{", ".intercalate (xs.map (·.store))}];",
        s!"for (int i = 0; i < {n}; i++) \{" ] ++
        (sh.calls d base (some (s.load "xs[i]"))).map (s!"    {·}") ++ ["}"]
      expect := xs.flatMap (sh.expect s d) }
  | .lit =>
    let xs := (constValues s d).zipIdx
    { name := sh.caseName s d p
      decls := helperDecls sh s d ++ xs.flatMap fun (x, k) => sh.probe s d s!"{base}_c{k}" x.atom false []
      body := xs.flatMap fun (_, k) => sh.calls d s!"{base}_c{k}" none
      expect := xs.flatMap fun (x, _) => sh.expect s d x }
  | .const =>
    let xs := (constValues s d).zipIdx
    { name := sh.caseName s d p
      decls := helperDecls sh s d ++ xs.flatMap fun (x, k) =>
        sh.probe s d s!"{base}_k{k}" "cv" false [s!"const {s.name} cv = {x.init};"]
      body := xs.flatMap fun (_, k) => sh.calls d s!"{base}_k{k}" none
      expect := xs.flatMap fun (x, _) => sh.expect s d x }

/-- 型の組1つの検査（形が持つ経路の全て） -/
def Shape.cases (sh : Shape) (s d : NumTy) (level : Level) (seed : Nat) : List ExecCase :=
  sh.paths.map fun p => sh.case s d p level seed

end CmVerify.Items.Cm.Conv06
