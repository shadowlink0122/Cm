import CmVerify.Items.Cm.Call04.Kinds

/-!
# CM-CALL-04 の、引数と戻り値の検査

関数ポインタを通した呼び出しで、引数と戻り値が、関数の型のとおりに届くことを、型と、関数ポインタの置き場所の組で確かめる。

- `arg_<型>_<場所>`: 関数が受け取った値を出力する
- `ret_<型>_<場所>`: 関数が返した値を、呼び出した側で出力する
- `arity_<個数>_<場所>`: 引数の個数を変えて、受け取った全ての値を出力する
-/

namespace CmVerify.Items.Cm.Call04

open CmVerify.Gen

/-- 関数ポインタの置き場所ごとの、宣言と、関数を呼び出す式 -/
structure Seat where
  tag : String
  /-- トップレベルの宣言（`id` は検査ごとに違う語、`sig` は関数ポインタの型の別名、`plain` は別名を使わない型、`f` は関数の名前） -/
  decls : (id sig plain f : String) → List String := fun _ _ _ _ => []
  /-- 呼び出しの前の文 -/
  start : (id sig f : String) → List String := fun _ _ _ => []
  /-- 呼び出し先の式 -/
  callee : (id : String) → String
  /-- 呼び出しの後で、両隣の値を確かめる文と、期待する行 -/
  after : List String × List String := ([], [])
  deriving Inhabited

namespace Seat

/-- 関数の名前で初期化したローカル変数 -/
def local' : Seat := { tag := "local", start := fun _ sig f => [s!"{sig} held = {f};"], callee := fun _ => "held" }

/-- グローバル変数 -/
def global : Seat := { tag := "global", decls := fun id sig _ f => [s!"{sig} held_{id} = {f};"], callee := fun id => s!"held_{id}" }

/-- 名前空間の変数（修飾した名前で呼ぶ） -/
def spaced : Seat := { tag := "namespace", decls := fun id sig _ f => ["\n".intercalate (braces s!"namespace held_{id}" [s!"{sig} held = {f};"])], callee := fun id => s!"held_{id}::held" }

/-- `static` 変数 -/
def static : Seat := { tag := "static", start := fun _ sig f => [s!"static {sig} held = {f};"], callee := fun _ => "held" }

/-- 固定長配列の要素（変数へ束ねてから呼ぶ） -/
def element : Seat := { tag := "element", start := fun _ sig f => [s!"{sig}[2] table = [{f}, {f}];", s!"{sig} held = table[1];"], callee := fun _ => "held" }

/-- 関数の戻り値（変数へ束ねてから呼ぶ） -/
def returned : Seat :=
  { tag := "returned", decls := fun id sig _ f => [fn s!"{sig} find_{id}()" [s!"return {f};"]], start := fun id sig _ => [s!"{sig} held = find_{id}();"], callee := fun _ => "held" }

/-- 構造体のフィールド（メソッドの形で呼ぶ） -/
def field : Seat :=
  { tag := "field", decls := fun id _ plain _ => [s!"struct Seat_{id} \{ long before; {plain} f; long after; }"]
    start := fun id _ f => [s!"Seat_{id} seat = Seat_{id}\{before: 31, f: {f}, after: 32};"], callee := fun _ => "seat.f"
    after := ([say "{seat.before} {seat.after}"], ["31 32"]) }

end Seat

/-- 引数の検査。関数は、受け取った値と番号を出力し、番号に1を足した数を返す -/
def argCase (k : Kind) (s : Seat) : ExecCase :=
  let id := s!"arg_{k.tag}_{s.tag}"
  let f := s!"take_{k.tag}"
  let sig := s!"Take_{k.tag}"
  let plain := s!"int*({k.inner}, int)"
  { name := id
    decls := dedup (k.uses ++ [fn s!"int {f}({k.ty} x, int n)" [say s!"in {k.view "x"} {hole "n"}", "return n + 1;"], s!"typedef {sig} = {plain};"] ++ s.decls id sig plain f)
    body := s.start id sig f ++ k.picks.zipIdx.flatMap (fun (n, i) =>
      [s!"{k.ty} v{i} = {k.lit n};", s!"int r{i} = {s.callee id}(v{i}, {n + 70});", say ("out " ++ hole s!"r{i}")]) ++ s.after.1
    expect := k.picks.flatMap (fun n => [.exact s!"in {k.shown n} {n + 70}" "関数が受け取った値", .exact s!"out {n + 71}" "戻り値"]) ++ s.after.2.map (.exact · "両隣の値") }

/-- 引数の検査（関数ポインタを仮引数で受け取った関数の中で呼ぶ） -/
def argParam (k : Kind) : ExecCase :=
  let id := s!"arg_{k.tag}_param"
  let f := s!"take_{k.tag}"
  let sig := s!"Take_{k.tag}"
  { name := id
    decls := dedup (k.uses ++ [fn s!"int {f}({k.ty} x, int n)" [say s!"in {k.view "x"} {hole "n"}", "return n + 1;"], s!"typedef {sig} = int*({k.inner}, int);",
      fn s!"int via_{id}({sig} held, {k.ty} x, int n)" ["return held(x, n);"]])
    body := k.picks.zipIdx.flatMap fun (n, i) => [s!"{k.ty} v{i} = {k.lit n};", s!"int r{i} = via_{id}({f}, v{i}, {n + 70});", say ("out " ++ hole s!"r{i}")]
    expect := k.picks.flatMap fun n => [.exact s!"in {k.shown n} {n + 70}" "関数が受け取った値", .exact s!"out {n + 71}" "戻り値"] }

/-- 番号から値を返す関数（値は、番号で選ぶ） -/
def giveDecl (k : Kind) : String :=
  fn s!"{k.ty} give_{k.tag}(int n)" ([say "in {n}"] ++ (k.picks.flatMap fun n => [s!"if (n == {n + 70}) \{", s!"    {k.ty} x{n} = {k.lit n};", s!"    return x{n};", "}"]) ++
    [s!"{k.ty} rest = {k.lit (k.picks.getLastD 0)};", "return rest;"])

/-- 戻り値の検査。関数は、受け取った番号を出力し、番号で決まる値を返す -/
def retCase (k : Kind) (s : Seat) : ExecCase :=
  let id := s!"ret_{k.tag}_{s.tag}"
  let f := s!"give_{k.tag}"
  let sig := s!"Give_{k.tag}"
  let plain := s!"{k.inner}*(int)"
  { name := id
    decls := dedup (k.uses ++ [giveDecl k, s!"typedef {sig} = {plain};"] ++ s.decls id sig plain f)
    body := s.start id sig f ++ k.picks.zipIdx.flatMap (fun (n, i) => [s!"{k.ty} r{i} = {s.callee id}({n + 70});", say s!"out {k.view s!"r{i}"}"]) ++ s.after.1
    expect := k.picks.flatMap (fun n => [.exact s!"in {n + 70}" "関数が受け取った値", .exact s!"out {k.shown n}" "戻り値"]) ++ s.after.2.map (.exact · "両隣の値") }

/-- 戻り値の検査（関数ポインタを仮引数で受け取った関数の中で呼ぶ） -/
def retParam (k : Kind) : ExecCase :=
  let id := s!"ret_{k.tag}_param"
  let f := s!"give_{k.tag}"
  let sig := s!"Give_{k.tag}"
  { name := id
    decls := dedup (k.uses ++ [giveDecl k, s!"typedef {sig} = {k.inner}*(int);", fn s!"{k.ty} via_{id}({sig} held, int n)" ["return held(n);"]])
    body := k.picks.zipIdx.flatMap fun (n, i) => [s!"{k.ty} r{i} = via_{id}({f}, {n + 70});", say s!"out {k.view s!"r{i}"}"]
    expect := k.picks.flatMap fun n => [.exact s!"in {n + 70}" "関数が受け取った値", .exact s!"out {k.shown n}" "戻り値"] }

/-- 値で受け渡しする型のうち、関数ポインタの仮引数などを通して渡せるもの以外 -/
def argCases : List ExecCase :=
  (Kind.scalars ++ Kind.references).map argParam ++ (Kind.aggregates ++ [Kind.long, .double, .text]).map (argCase · .local') ++
  [argCase .ulong .global, argCase .text .global, argCase .ref .global, argCase .tiny .static, argCase .double .static, argCase .text .static,
   argCase .long .element, argCase .float .element, argCase .text .element, argCase .ushort .returned, argCase .udouble .returned, argCase .text .returned, argCase .text .spaced]

/-- 構造体や配列などを、関数ポインタの仮引数を通して値で渡す検査 -/
def argByValueCases : List ExecCase :=
  Kind.aggregates.map argParam ++ [argCase .pair .global, argCase .pair .static, argCase .pair .element, argCase .pair .returned]

/-- フィールドの関数ポインタへ、そのままの幅で渡る型の引数 -/
def argFieldCases : List ExecCase := (Kind.scalars ++ Kind.references ++ [Kind.triple, .shape]).map (argCase · .field)

/-- フィールドの関数ポインタへ、値で渡す構造体と配列の引数 -/
def argFieldByValueCases : List ExecCase := [argCase .single .field, argCase .pair .field, argCase .threeInts .field]

def retCases : List ExecCase :=
  Kind.all.map retParam ++ (Kind.aggregates ++ [Kind.long, .double, .text]).map (retCase · .local') ++
  [retCase .ulong .global, retCase .pair .global, retCase .text .global, retCase .tiny .static, retCase .floats .static, retCase .large .static,
   retCase .long .element, retCase .threeInts .element, retCase .shape .element, retCase .double .returned, retCase .triple .returned, retCase .ref .returned, retCase .text .spaced, retCase .pair .spaced]

/-- フィールドの関数ポインタの、`int` と同じ幅の戻り値 -/
def retFieldCases : List ExecCase := [Kind.int, .uint, .tone, .single].map (retCase · .field)

/-- フィールドの関数ポインタの、2つ以上の値を持つ戻り値 -/
def retFieldByValueCases : List ExecCase := [Kind.pair, .floats, .threeInts].map (retCase · .field)

/-! ## 引数の個数 -/

/-- 引数の型の並び（`n` 個） -/
def mixed (n : Nat) : List Kind := (List.range n).map fun i => ([Kind.int, .long, .double, .text, .bool, .tiny, .float, .ulong, .char][i % 9]?).getD default

/-- 引数を並べた関数の検査（関数は、全ての値を出力し、個数を返す） -/
def arityCase (tag : String) (ks : List Kind) (s : Seat) : ExecCase :=
  let id := s!"arity_{tag}_{s.tag}"
  let f := s!"many_{tag}"
  let sig := s!"Many_{tag}"
  let plain := s!"int*({", ".intercalate (ks.map (·.inner))})"
  let at' := ks.zipIdx
  { name := id
    decls := dedup (ks.flatMap (·.uses) ++ [fn s!"int {f}({", ".intercalate (at'.map fun (k, i) => s!"{k.ty} a{i}")})"
      [say ("in" ++ String.join (at'.map fun (k, i) => " " ++ k.view s!"a{i}")), s!"return {ks.length};"], s!"typedef {sig} = {plain};"] ++ s.decls id sig plain f)
    body := s.start id sig f ++ at'.map (fun (k, i) => s!"{k.ty} v{i} = {k.lit (i + 3)};") ++
      [s!"int r = {s.callee id}({", ".intercalate (at'.map fun (_, i) => s!"v{i}")});", say "out {r}"] ++ s.after.1
    expect := [.exact ("in" ++ String.join (at'.map fun (k, i) => " " ++ k.shown (i + 3))) "関数が受け取った値", .exact s!"out {ks.length}" "戻り値"] ++ s.after.2.map (.exact · "両隣の値") }

def arityCases : List ExecCase :=
  ((List.range 10).map fun n => arityCase s!"{n}" (mixed n) .returned) ++ ([0, 1, 4, 9].map fun n => arityCase s!"{n}" (mixed n) .field) ++
  ([Seat.global, .field, .returned].flatMap fun s => [arityCase "ints12" (List.replicate 12 Kind.int) s, arityCase "doubles12" (List.replicate 12 Kind.double) s, arityCase "mixed18" (mixed 18) s])

end CmVerify.Items.Cm.Call04
