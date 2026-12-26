import CmVerify.Items.Cm.Call07.Forms

/-!
# CM-CALL-07 の、式と左辺の場所を変える検査

- `place_` — 複合代入の左辺の場所（変数、フィールド、配列の要素、ポインタの先、グローバル変数など）を変える
- `use_` — 演算の結果と、被演算子の場所（実引数、戻り値、フィールド、条件など）を変える

どの検査も、書き換えた値だけでなく、前後に置いた値も出力する。
演算子は、場所ごとに変える。
-/

namespace CmVerify.Items.Cm.Call07

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Operator

/-- 場所の検査に使う、値を囲む構造体と補助の宣言 -/
def placeDecls (k : Kind) (iface : Bool) : List String :=
  let n := k.name
  k.allDecls iface ++
    [ s!"struct Hold_{n} \{ long before; {n} v; long after; }",
      s!"struct Deep_{n} \{ tiny t; Hold_{n} h; {n}[2] ks; long last; }",
      s!"{n} echo_{n}({n} v) \{ return v; }",
      s!"{n} mk_{n}(int which) \{ if (which == 0) \{ return {k.litAt 0}; } if (which == 1) \{ return {k.litAt 1}; } return {k.litAt 2}; }",
      s!"impl {n} \{ {n} me() \{ return self; } }" ]

/-- 1つの場所（検査の本体と、期待する行を、演算子から作る） -/
structure Place where
  name : String
  decls : List String := []
  body : List String
  expect : List Line
  deriving Inhabited

/-- 番兵の値 -/
def fence : String := "before: -6000000006"
/-- 番兵の出力 -/
def putFence (e : String) : String := "println(\"fence {" ++ e ++ ".before} {" ++ e ++ ".after}\");"
/-- 番兵の行 -/
def fenceLine : Line := .exact "fence -6000000006 7000000007"

/-- 複合代入の左辺の場所の表（`op` は演算子。`w` は右の値の変数で、2つ目の値を持つ） -/
def places (k : Kind) (op : BinOp) : List Place :=
  let n := k.name
  let sy := op.symbol ++ "="
  let hold (v : String) := s!"Hold_{n}\{{fence}, v: {v}, after: 7000000007}"
  let deep := s!"Deep_{n}\{t: 1, h: {hold (k.litAt 0)}, ks: [{k.litAt 2}, {k.litAt 0}], last: 9}"
  let arr := s!"{n}[3] xs = [{k.litAt 2}, {k.litAt 0}, {k.litAt 1}];"
  let r := compound (k.ap op) (k.val 0) (k.val 1)
  let w := k.var "w" 1
  let xsAll := ["for (int j = 0; j < 3; j++) { " ++ k.put "x" "xs[j]" ++ " }"]
  let xsLines := [line "x" (k.val 2), line "x" r, line "x" (k.val 1)]
  [ ⟨"field", [], [w, s!"Hold_{n} h = {hold (k.litAt 0)};", s!"h.v {sy} w;", k.put "v" "h.v", putFence "h"], [line "v" r, fenceLine]⟩,
    ⟨"nested_field", [], [w, s!"Deep_{n} d = {deep};", s!"d.h.v {sy} w;", k.put "v" "d.h.v", putFence "d.h", k.put "k" "d.ks[0]"],
      [line "v" r, fenceLine, line "k" (k.val 2)]⟩,
    ⟨"field_array", [], [w, s!"Deep_{n} d = {deep};", "int i = 1;", s!"d.ks[i] {sy} w;", k.put "k" "d.ks[0]", k.put "k" "d.ks[1]", "println(\"last {d.last}\");"],
      [line "k" (k.val 2), line "k" r, .exact "last 9"]⟩,
    ⟨"array", [], [w, arr, "int i = 1;", s!"xs[i] {sy} w;"] ++ xsAll, xsLines⟩,
    ⟨"array_const", [], [w, arr, s!"xs[1] {sy} w;"] ++ xsAll, xsLines⟩,
    ⟨"array_field", [], [w, s!"Hold_{n}[2] hs = [{hold (k.litAt 2)}, {hold (k.litAt 0)}];", "int i = 1;", s!"hs[i].v {sy} w;",
      k.put "v" "hs[0].v", k.put "v" "hs[1].v", putFence "hs[0]", putFence "hs[1]"],
      [line "v" (k.val 2), line "v" r, fenceLine, fenceLine]⟩,
    ⟨"slice", [], [w, s!"{n}[] xs = [{k.litAt 2}, {k.litAt 0}, {k.litAt 1}];", "int i = 1;", s!"xs[i] {sy} w;"] ++ xsAll, xsLines⟩,
    ⟨"pointer", [s!"void grow_ptr_{n}({n}* p, {n} r) \{ *p {sy} r; }"], [w, s!"Hold_{n} h = {hold (k.litAt 0)};", s!"grow_ptr_{n}(&h.v, w);", k.put "v" "h.v", putFence "h"],
      [line "v" r, fenceLine]⟩,
    ⟨"pointer_field", [s!"void grow_field_{n}(Hold_{n}* p, {n} r) \{ p->v {sy} r; }"],
      [w, s!"Hold_{n}[2] hs = [{hold (k.litAt 2)}, {hold (k.litAt 0)}];", s!"grow_field_{n}(&hs[1], w);", k.put "v" "hs[0].v", k.put "v" "hs[1].v", putFence "hs[1]"],
      [line "v" (k.val 2), line "v" r, fenceLine]⟩,
    ⟨"pointer_offset", [s!"void grow_at_{n}({n}* p, int i, {n} r) \{ *(p + i) {sy} r; }"], [w, arr, s!"grow_at_{n}(&xs[0], 1, w);"] ++ xsAll, xsLines⟩,
    ⟨"global", [s!"{n} place_g_{n} = {k.litAt 0};"], [w, s!"place_g_{n} {sy} w;", k.put "g" s!"place_g_{n}"], [line "g" r]⟩,
    ⟨"global_field", [s!"Hold_{n} place_h_{n} = {hold (k.litAt 0)};"], [w, s!"place_h_{n}.v {sy} w;", k.put "g" s!"place_h_{n}.v", putFence s!"place_h_{n}"],
      [line "g" r, fenceLine]⟩,
    ⟨"static", [s!"void keep_{n}({n} r) \{ static {n} st = {k.litAt 0}; st {sy} r; {k.put "st" "st"} }"], [w, s!"keep_{n}(w);", s!"keep_{n}(w);"],
      [line "st" r, line "st" (compound (k.ap op) r (k.val 1))]⟩,
    ⟨"self_field", [s!"impl Hold_{n} \{ void grow_self({n} r) \{ self.v {sy} r; } }"], [w, s!"Hold_{n} h = {hold (k.litAt 0)};", "h.grow_self(w);", k.put "v" "h.v", putFence "h"],
      [line "v" r, fenceLine]⟩,
    ⟨"same_value", [], [k.var "v" 0, s!"v {sy} v;", k.put "v" "v"], [line "v" (k.ap op (k.val 0) (k.val 0))]⟩,
    ⟨"written_out", [], [w, k.var "v" 0, s!"v = v {op.symbol} w;", k.put "v" "v", s!"v = w {op.symbol} v;", k.put "v" "v"],
      [line "v" r, line "v" (k.ap op (k.val 1) r)]⟩ ]

/-- 左辺の場所の検査 -/
def placeCases (k : Kind) (iface : Bool) (base : Nat) : List ExecCase :=
  (List.range (places k .add).length).map fun n =>
    let op := ops[(n * 3 + base) % 10]!
    let p := (places k op)[n]!
    { name := s!"place_{k.name}_{p.name}", decls := placeDecls k iface ++ p.decls, body := p.body, expect := p.expect }

/-- 演算の結果と被演算子の場所の表 -/
def uses (k : Kind) (op : BinOp) : List Place :=
  let n := k.name
  let sy := op.symbol
  let v := k.val
  let r := k.ap op (v 0) (v 1)
  let ab := [k.var "a" 0, k.var "b" 1]
  let sum := s!"a {sy} b"
  let hold (x : String) := s!"Hold_{n}\{{fence}, v: {x}, after: 7000000007}"
  let slot := (k.slots[0]!)
  let first (x : Obj) : String := (x[0]!).out
  [ ⟨"argument", [], ab ++ [s!"{n} x = echo_{n}({sum});", k.put "x" "x", k.put "x" s!"echo_{n}(a) {sy} echo_{n}(b)"], [line "x" r, line "x" r]⟩,
    ⟨"field_init", [], ab ++ [s!"Hold_{n} h = {hold sum};", k.put "v" "h.v", putFence "h"], [line "v" r, fenceLine]⟩,
    ⟨"field_assign", [], ab ++ [s!"Hold_{n} h = {hold "a"};", s!"h.v = b {sy} h.v;", k.put "v" "h.v", putFence "h"],
      [line "v" (k.ap op (v 1) (v 0)), fenceLine]⟩,
    ⟨"elements", [], ab ++ [s!"{n}[3] xs = [{sum}, b {sy} a, b];", "int i = 2;", s!"xs[i] = xs[0] {sy} xs[1];", "for (int j = 0; j < 3; j++) { " ++ k.put "x" "xs[j]" ++ " }"],
      [line "x" r, line "x" (k.ap op (v 1) (v 0)), line "x" (k.ap op r (k.ap op (v 1) (v 0)))]⟩,
    ⟨"push", [], ab ++ [s!"{n}[] xs = [];", s!"xs.push({sum});", s!"xs.push(xs[0] {sy} b);", "println(\"{xs.len()}\");", k.put "x" "xs[0]", k.put "x" "xs[1]"],
      [.exact "2", line "x" r, line "x" (k.ap op r (v 1))]⟩,
    ⟨"read_field", [], ab ++ ["println(\"" ++ hole slot.2 s!"({sum}){slot.1}" ++ "\");"], [.exact (first r)]⟩,
    ⟨"receiver", [], ab ++ [s!"{n} x = ({sum}).me();", k.put "x" "x", s!"{n} y = a.me() {sy} b.me();", k.put "y" "y"], [line "x" r, line "y" r]⟩,
    ⟨"ternary", [s!"{n} pick_{n}(bool c, {n} l, {n} r) \{ return c ? l {sy} r : r {sy} l; }"],
      ab ++ [k.put "t" s!"pick_{n}(true, a, b)", k.put "f" s!"pick_{n}(false, a, b)", "bool c = b.me() == b;", s!"{n} x = (c ? a : b) {sy} b;", k.put "x" "x"],
      [line "t" r, line "f" (k.ap op (v 1) (v 0)), line "x" r]⟩,
    ⟨"call_operands", [], [s!"{n} x = mk_{n}(0) {sy} mk_{n}(1);", k.put "x" "x", s!"{n} y = mk_{n}(2) {sy} (mk_{n}(1) {sy} mk_{n}(0));", k.put "y" "y"],
      [line "x" r, line "y" (k.ap op (v 2) (k.ap op (v 1) (v 0)))]⟩,
    ⟨"pointer_operands", [s!"{n} via_{n}({n}* p, {n}* q) \{ return *p {sy} *q; }"], ab ++ [k.put "x" s!"via_{n}(&a, &b)", k.put "x" s!"via_{n}(&b, &b)"],
      [line "x" r, line "x" (k.ap op (v 1) (v 1))]⟩,
    ⟨"place_operands", [s!"{n} use_g_{n} = {k.litAt 2};", s!"const {n} USE_K_{n} = {k.litAt 0};"],
      ab ++ [s!"Hold_{n} h = {hold "a"};", s!"{n}[2] xs = [a, b];", "int i = 1;", s!"{n} x = h.v {sy} xs[i];", k.put "x" "x", s!"{n} y = use_g_{n} {sy} USE_K_{n};", k.put "y" "y"],
      [line "x" r, line "y" (k.ap op (v 2) (v 0))]⟩,
    ⟨"loop", [], [s!"{n}[3] xs = [{k.litAt 0}, {k.litAt 1}, {k.litAt 2}];", k.var "acc" 1, s!"for ({n} x in xs) \{ acc = acc {sy} x; }", k.put "acc" "acc"],
      [line "acc" ((List.range 3).foldl (fun acc j => k.ap op acc (v j)) (v 1))]⟩,
    ⟨"recursion", [s!"{n} fold_{n}(int left, {n} acc, {n} x) \{ if (left == 0) \{ return acc; } return fold_{n}(left - 1, acc {sy} x, x); }"],
      ab ++ [k.put "r" s!"fold_{n}(4, a, b)"], [line "r" ((List.range 4).foldl (fun acc _ => k.ap op acc (v 1)) (v 0))]⟩,
    ⟨"lambda", [s!"typedef Fn{n} = {n}*({n}, {n});"], ab ++ [s!"Fn{n} joined = ({n} l, {n} r) => l {sy} r;", s!"{n} x = joined(a, b);", k.put "x" "x"], [line "x" r]⟩ ]

/-- 比較の結果を条件に使う場所の表 -/
def conditions (k : Kind) : List Place :=
  let n := k.name
  let c (op : CmpOp) (a b : Nat) : String := toString (k.cmpVal op a b)
  let xs := s!"{n}[3] xs = [{k.litAt 0}, {k.litAt 1}, {k.litAt 2}];"
  let pairs := (List.range 3).flatMap fun a => (List.range 3).map fun b => (a, b)
  let each (f : String) := "for (int i = 0; i < 3; i++) { for (int j = 0; j < 3; j++) { println(\"{" ++ f ++ "(xs[i], xs[j])}\"); } }"
  let tree : Cond Obj := .or (.and (.cmp .lt (.leaf "l" []) (.leaf "r" [])) (.cmp .ne (.leaf "r" []) (.leaf "l" []))) (.not (.cmp .ge (.leaf "l" []) (.leaf "r" [])))
  let value (a b : Nat) : Bool :=
    let t : Cond Obj := .or (.and (.cmp .lt (.leaf "l" (k.val a)) (.leaf "r" (k.val b))) (.cmp .ne (.leaf "r" (k.val b)) (.leaf "l" (k.val a))))
      (.not (.cmp .ge (.leaf "l" (k.val a)) (.leaf "r" (k.val b))))
    (t.eval k.defs).getD false
  [ ⟨"if", [s!"int rank_{n}({n} l, {n} r) \{ if (l < r) \{ return 1; } else if (l == r) \{ return 2; } else if (l >= r) \{ return 3; } return 4; }"],
      [xs, each s!"rank_{n}"], pairs.map fun (a, b) => .exact (if k.cmpVal .lt a b then "1" else if k.cmpVal .eq a b then "2" else "3")⟩,
    ⟨"ternary", [s!"int side_{n}({n} l, {n} r) \{ return l > r ? 10 : 20; }"], [xs, each s!"side_{n}"],
      pairs.map fun (a, b) => .exact (if k.cmpVal .gt a b then "10" else "20")⟩,
    ⟨"logic", [s!"bool both_{n}({n} l, {n} r) \{ return {tree.source}; }"], [xs, each s!"both_{n}"], pairs.map fun (a, b) => .exact (toString (value a b))⟩,
    ⟨"while", [], [xs, "int i = 0;", "while (xs[i] != xs[1]) { i++; }", "println(\"{i}\");"],
      [.exact (toString ((List.range 3).find? (fun a => k.cmpVal .eq a 1) |>.getD 9))]⟩,
    ⟨"stored", [], [xs, "bool[2] bs = [xs[0] <= xs[1], xs[1] <= xs[0]];", "bs[0] = !bs[0];", "bool t = (xs[0] == xs[2]) == (xs[1] == xs[1]);", "println(\"{bs[0]} {bs[1]} {t}\");"],
      [.exact s!"{!k.cmpVal .le 0 1} {c .le 1 0} {k.cmpVal .eq 0 2 == k.cmpVal .eq 1 1}"]⟩ ]

/-- 演算の結果と、比較の結果の場所の検査 -/
def useCases (k : Kind) (iface : Bool) (base : Nat) : List ExecCase :=
  ((List.range (uses k .add).length).map fun n =>
    let p := (uses k ops[(n * 7 + base) % 10]!)[n]!
    { name := s!"use_{k.name}_{p.name}", decls := placeDecls k iface ++ p.decls, body := p.body, expect := p.expect }) ++
  (conditions k).map fun p =>
    { name := s!"use_{k.name}_condition_{p.name}", decls := placeDecls k iface ++ p.decls, body := p.body, expect := p.expect }

end CmVerify.Items.Cm.Call07
