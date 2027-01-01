import CmVerify.Items.Cm.Conv02.Types

/-!
# CM-CONV-03 への追加: `bool` と、浮動小数、ポインタの間の `as`

`docs/design/CANONICAL_SPEC.md` の10.12節は、`bool` との変換を次のように定めている。

- `x as bool` は `x != 0` と同じ比較である（`0.5` とNaNは `true`、`-0.0` は `false` になる）
- ポインタは `null` との比較であり、`null` 以外は `true` になる
- `bool` から数値型への変換は、`false` が `0`、`true` が `1` になる

元の `CM-CONV-03` は、演算の表から作っていて、整数と `char` だけを確かめている。
ここでは、浮動小数とポインタとの変換を、実行の照合で確かめる。

| 名前の始まり | 形 |
|---|---|
| `bool_run_` | 浮動小数の値の配列をループで回し、`bool` へ変換する |
| `bool_const_` | リテラル、`const`、グローバル変数の初期化子の中で、`bool` へ変換する |
| `bool_to_` | `bool` の値を、浮動小数へ変換する |
| `bool_again_` | `bool` を経由して、数値へ変換する（`(d as bool) as int`） |
| `bool_pointer` | ポインタを `bool` へ変換する |
-/

namespace CmVerify.Items.Cm.Conv03Float

open CmVerify.Gen
open CmVerify.Spec.Float
open CmVerify.Items.Cm.Conv02

/-- `0` と比べた結果（NaNは `0` と等しくないので `true` になる） -/
def truth (t : FloatTy) (bits : Nat) : Bool := ne t.fmt bits (zeroBits t.fmt false)

#guard truth .double 0x3FE0000000000000
#guard truth .double 0x7FF8000000000000
#guard !truth .double 0x8000000000000000
#guard truth .float 1

/-- 符号を付けられる値（`0`、最小の非正規化数、`0.5`、`1`、下位の8ビットが `0` の整数、最大の有限の値、無限大、NaN） -/
def values (t : FloatTy) : List Nat :=
  let f := t.fmt
  let half := [0, 1, 2 ^ f.fw, ofRat f 1 2 false, ofRat f 1 1 false, ofRat f 256 1 false, ofRat f 65536 1 false, ofRat f (2 ^ 32) 1 false,
    infBits f false - 1, infBits f false, nanBits f]
  if t.nonNeg then half else half ++ half.map (signBit f true + ·)

def num (t : FloatTy) : NumTy := .flt t

/-- 値の配列をループで回す検査 -/
def runCase (t : FloatTy) : ExecCase :=
  let vs := values t
  { name := s!"bool_run_{t.name}"
    decls := (num t).loadDecls ++ [s!"bool truth_{t.name}({t.name} d) \{ return d as bool; }"]
    body := [s!"{(num t).storeTy}[{vs.length}] xs = [{", ".intercalate (vs.map fun (v : Nat) => intText v)}];", s!"for (int i = 0; i < {vs.length}; i++) \{",
      s!"    println(\"\{truth_{t.name}({(num t).load "xs[i]"})}\");", "}"]
    expect := vs.map fun v => Line.exact (toString (truth t v)) s!"{hex t.fmt v} as bool" }

/-- リテラルで書ける値（表記と、真かどうか） -/
def written : List (String × Bool) := [("0.0", false), ("-0.0", false), ("0.5", true), ("-0.25", true), ("256.0", true), ("1.0", true), ("0.001", true)]

/-- リテラル、`const`、グローバル変数の初期化子の中の変換 -/
def constCase (t : FloatTy) : ExecCase :=
  let ws := (written.filter fun (s, _) => !(t.nonNeg && s.startsWith "-")).zipIdx
  let atom := fun (s : String) => if t == .double then (if s.startsWith "-" then s!"({s})" else s) else s!"({s} as {t.name})"
  { name := s!"bool_const_{t.name}"
    decls := ws.map fun ((s, _), i) => s!"bool g_{t.name}_{i} = {atom s} as bool;"
    body := ws.flatMap fun ((s, _), i) => [s!"println(\"\{{atom s} as bool}\");", s!"const {t.name} c{i} = {s};", s!"println(\"\{c{i} as bool}\");", s!"println(\"\{g_{t.name}_{i}}\");"]
    expect := ws.flatMap fun ((s, b), _) => ["リテラル", "const", "グローバル変数"].map fun w => Line.exact (toString b) s!"{w}の {s} as bool（{t.name}）" }

/-- `bool` から浮動小数への変換 -/
def toCase (t : FloatTy) : ExecCase :=
  let one := fun (b : Bool) => toString (ofRat t.fmt (if b then 1 else 0) 1 false)
  { name := s!"bool_to_{t.name}"
    decls := (num t).showDecls ++ [s!"{t.name} make_{t.name}(bool b) \{ return b as {t.name}; }", s!"{t.name} h_{t.name} = true as {t.name};"]
    body := ["int seven = 7;"] ++ [s!"make_{t.name}(true)", s!"make_{t.name}(false)", s!"make_{t.name}(seven > 3)", s!"true as {t.name}", s!"(seven < 3) as {t.name}", s!"h_{t.name}"].map
      fun e => s!"println(\"\{{(num t).shown e}}\");"
    expect := [(true, "仮引数"), (false, "仮引数"), (true, "比較の結果を渡した仮引数"), (true, "リテラル"), (false, "比較の結果"), (true, "グローバル変数")].map
      fun (b, w) => Line.exact (one b) s!"{w}の {b} as {t.name}" }

/-- `bool` を経由した変換 -/
def againCase (t : FloatTy) : ExecCase :=
  let vs := (values t).filter (!isNaN t.fmt ·)
  let load := fun (v : Nat) => (num t).load (intText v)
  { name := s!"bool_again_{t.name}"
    decls := (num t).loadDecls ++ [s!"int count_{t.name}({t.name} d) \{ return (d as bool) as int; }", s!"long wide_{t.name}({t.name} d) \{ return (d as bool) as long; }"]
    body := vs.flatMap fun v => [s!"println(\"\{count_{t.name}({load v})}\");", s!"println(\"\{wide_{t.name}({load v})}\");"]
    expect := vs.flatMap fun v => ["int", "long"].map fun d => Line.exact (if truth t v then "1" else "0") s!"({hex t.fmt v} as bool) as {d}" }

/-- ポインタの変換 -/
def pointerCase : ExecCase :=
  { name := "bool_pointer"
    decls := ["struct Node { int id; Node* next; }", "bool here(int* p) { return p as bool; }", "bool linked(Node n) { return n.next as bool; }"]
    body := ["int x = 0;", "int* p = &x;", "int* none = null as int*;", "println(\"{here(p)} {here(none)}\");", "println(\"{p as bool} {none as bool}\");",
      "void* raw = p as void*;", "println(\"{raw as bool} {(null as void*) as bool}\");",
      "Node last = Node{id: 2, next: null as Node*};", "Node first = Node{id: 1, next: &last};", "println(\"{linked(first)} {linked(last)}\");",
      "if (p as bool) { println(\"set\"); }", "if (!(none as bool)) { println(\"unset\"); }",
      "println(\"{(p as bool) as int} {(none as bool) as int}\");"]
    expect := [.exact "true false" "仮引数のポインタ", .exact "true false" "ローカル変数のポインタ", .exact "true false" "`void*`", .exact "true false" "フィールドのポインタ",
      .exact "set" "条件に書いた、`null` でないポインタ", .exact "unset" "条件に書いた `null`", .exact "1 0" "`bool` を経由して `int` へ変換した値"] }

def batches (_ : Level) (_ : Nat) : List Batch :=
  (FloatTy.all.map fun t => ({ name := s!"bool-{t.name}", cases := [runCase t, constCase t, toCase t, againCase t] } : Batch)) ++
  [{ name := "bool-pointer", cases := [pointerCase] }]

def item : Item := { id := "CM-CONV-03", minCases := 17, exec := batches }

#guard item.minCases == ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

end CmVerify.Items.Cm.Conv03Float
