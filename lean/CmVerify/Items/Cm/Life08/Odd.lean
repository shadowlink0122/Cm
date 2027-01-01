import CmVerify.Items.Cm.Life08.Updates
import CmVerify.Items.Cm.Life08.Functions

/-!
# CM-LIFE-08 の、今の `cm` で誤る形の検査と、コンパイルエラーを期待する検査

他の検査を巻き込まないように、`odd` の検査は、検査ごとに別のプログラムにする。
-/

namespace CmVerify.Items.Cm.Life08

open CmVerify.Gen
open CmVerify.Spec

/-- 型を付けないリテラルで書く、初期の値（`tiny` と `short` は正の値、`long` は `int` に収まる負の値、他は最上位のビットが立つ値） -/
def plainFirst : IntTy → Int
  | .tiny => 100
  | .short => 30000
  | .long => -7
  | t => (intValues t).headD 0

/-- 初期化子に、型を付けない整数のリテラルを書く（値は、変数の型に収まる） -/
def plainCase (t : IntTy) : ExecCase :=
  let first := plainFirst t
  let lit := if first > IntTy.long.maxVal then s!"0x{String.ofList (Nat.toDigits 16 first.toNat)}" else toString first
  seqCase s!"plain_{t.name}" [s!"{t.name} plain_{t.name}({t.name} d) \{ static {t.name} s = {lit}; s = s + d; return s; }"] (callOf s!"plain_{t.name}")
    (acc first) [0, 1, 20]

/-- スライスへ、呼び出しごとに1つの要素を足して、長さと全ての要素を返す -/
def pushCase (name elem init : String) (first : List String) (args : List String) (quoted : Bool) : ExecCase :=
  let x := if quoted then "[\" + x + \"]" else "{x}"
  seqCase s!"push_{name}" [s!"string push_{name}({elem} v) \{ static {elem}[] s{init}; s.push(v); string r = \"\{s.len()}\"; for (int i = 0; i < s.len() as int; i++) \{ {elem} x = s[i]; r = r + \" {x}\"; } return r; }"]
    (fun (a : String) => let q := if quoted then "\"" else ""; s!"push_{name}({q}{a}{q})")
    (Static.always first fun s a => let v := s ++ [a]; (v, " ".intercalate (toString v.length :: v.map fun e => if quoted then s!"[{e}]" else e))) args

#guard IntTy.arith.all fun t => t.minVal ≤ plainFirst t && plainFirst t + 21 ≤ t.maxVal

/-- デストラクタを持つ値を、`static` 変数へ代入する検査（破棄した値は、`g_gone` に3桁ずつ並べて記録する。3つの場所の `slot` 番目だけへ代入する） -/
def dropCase (name ty init write : String) (decls view : List String) (first : List Int) (slot : Nat) : ExecCase :=
  seqCase s!"drop_{name}" (["long g_gone = 0;", "struct Token { long id; }", "impl Token { ~self() { g_gone = g_gone * (1000 as long) + self.id; } }"] ++ decls ++
      [s!"string drop_{name}(long k) \{ static {ty} s = {init}; if (k != 0) \{ {write} } return {joined (view ++ ["g_gone"])}; }"])
    (fun (k : Int) => s!"drop_{name}({k})")
    (Static.always (first.getD slot 0, []) fun s k =>
      let v := if k == 0 then s else Static.overwrite s k
      (v, " ".intercalate (((first.set slot v.1) ++ [v.2.foldl (· * 1000 + ·) 0]).map toString)))
    [0, 501, 0, 502, 503, 0]

/-- 今の `cm` で誤る形の検査 -/
def oddCases : List ExecCase := IntTy.arith.map plainCase ++ [
  -- 幅の違う整数の代入
  seqCase "assign_narrow" ["long assign_narrow(int v) { static long s = 5000000000; s = v; s = s + (1 as long); return s; }"] (callOf "assign_narrow")
    (Static.always 5000000000 fun _ v => (v + 1, toString (v + 1))) [7, -8, 0],
  seqCase "assign_literal" ["utiny assign_literal() { static utiny s = 200 as utiny; s += 1; return s; }"] (fun (_ : Unit) => hole "assign_literal()")
    (Static.always 200 fun (s : Int) _ => (s + 1, toString (s + 1))) [(), (), ()],
  -- スライス
  pushCase "int" "int" " = []" [] ["5", "60", "700"] false, pushCase "string" "string" " = []" [] ["a", "bc", "d"] true, pushCase "bare" "int" "" [] ["5", "60", "700"] false,
  -- 初期化子の無い構造体の中のスライス
  seqCase "push_field_bare" ["struct Bag { int n; int[] items; }", "string push_field_bare(int v) { static Bag s; s.n = s.n + 1; s.items.push(v); return \"{s.n} {s.items.len()}\"; }"] (fun (a : Int) => s!"push_field_bare({a})")
    (Static.always 0 fun (s : Int) _ => (s + 1, s!"{s + 1} {s + 1}")) [5, 60, 700],
  -- 初期化子の無い変数の、古い値の写し
  seqCase "old_value_bare" ["int old_value_bare(int d) { static int s; int old = s; s = s + d; return old; }"] (callOf "old_value_bare") (Static.always 0 fun s d => (s + d, toString s)) [5, 60, 700],
  seqCase "old_value_postfix" ["int old_value_postfix() { static int s; return s++; }"] (fun (_ : Unit) => hole "old_value_postfix()") (Static.always 0 fun (s : Int) _ => (s + 1, toString s)) [(), (), ()],
  -- デストラクタを持つ値の代入（前の値が1回だけ破棄される。`self` のフィールドへの代入は、今の `cm` でも正しい対照である）
  dropCase "whole" "Token" "Token{id: 500}" "s = Token{id: k};" [] ["s.id"] [500] 0,
  dropCase "field" "Crate" "Crate{n: 9, t: Token{id: 500}}" "s.t = Token{id: k};" ["struct Crate { int n; Token t; }"] ["s.n", "s.t.id"] [9, 500] 1,
  dropCase "element" "Token[2]" "[Token{id: 400}, Token{id: 500}]" "s[1] = Token{id: k};" [] ["s[0].id", "s[1].id"] [400, 500] 1,
  dropCase "self_field" "Crate" "Crate{n: 9, t: Token{id: 500}}" "s.put(k);" ["struct Crate { int n; Token t; }", "impl Crate { void put(long k) { self.t = Token{id: k}; } }"] ["s.n", "s.t.id"] [9, 500] 1,
  -- 初期化子の中の `match` と、`Option` のメソッド（どちらも、初期化子は1回だけ評価される）
  seqCase "effect_match" ["int g_picked = 0;", "int pick_next() { g_picked = g_picked + 1; return g_picked; }", "string effect_match(int k) { static string s = match (pick_next()) { 1 => \"first\", _ => \"other\" }; return \"{s} {g_picked}\"; }"]
    (fun (k : Int) => s!"effect_match({k})") (Static.always () fun s _ => (s, "first 1")) [0, 0, 0],
  seqCase "effect_option" ["int g_found = 0;", "Option<int> find_at(int k) { g_found = g_found + 1; return Option::Some(k + 40); }", "string effect_option(int k) { static int n = find_at(2).unwrap_or(-1); return \"{n} {g_found}\"; }"]
    (fun (k : Int) => s!"effect_option({k})") (Static.always () fun s _ => (s, "42 1")) [0, 0, 0],
  -- 兄弟のブロックの、同じ名前の変数（別の変数である）
  multiCase "sibling_branches" ["int sibling_branches(int k, int d) { if (k == 0) { static int n = 10; n = n + d; return n; } else { static int n = 200; n = n + d; return n; } }"]
    [(fun d => hole s!"sibling_branches(0, {d})", acc 10), (fun d => hole s!"sibling_branches(1, {d})", acc 200)] [(0, 1), (0, 1), (1, 1), (1, 1), (0, 1)],
  multiCase "sibling_bare" ["int sibling_bare(int k, int d) { if (k == 0) { static int n; n = n + d; return n; } static int n; n = n - d; return n; }"]
    [(fun d => hole s!"sibling_bare(0, {d})", acc 0), (fun d => hole s!"sibling_bare(1, {d})", fun d => acc 0 (-d))] [(0, 5), (0, 60), (1, 1), (1, 1), (0, 700)],
  multiCase "sibling_loops" ["int sibling_loops(int k, int d) { int t = 0; for (int i = 0; i < 1 - k; i++) { static int n = 10; n = n + d; t = n; } for (int i = 0; i < k; i++) { static int n = 200; n = n + d; t = n; } return t; }"]
    [(fun d => hole s!"sibling_loops(0, {d})", acc 10), (fun d => hole s!"sibling_loops(1, {d})", acc 200)] [(0, 1), (1, 1), (0, 1), (1, 1)],
  multiCase "sibling_types" ["long sibling_types(int k, int d) { if (k == 0) { static long n = 5000000000; n = n + (d as long); return n; } else { static int n = 200; n = n + d; return n as long; } }"]
    [(fun d => hole s!"sibling_types(0, {d})", acc 5000000000), (fun d => hole s!"sibling_types(1, {d})", acc 200)] [(0, 1), (0, 1), (1, 1), (1, 1), (0, 1)],
  -- 関数の名前と変数の名前を `_` でつないだものが同じになる、別々の関数の変数
  multiCase "joined_name" ["int joined(int d) { static int name_n = 10; name_n = name_n + d; return name_n; }", "int joined_name(int d) { static int n = 200; n = n + d; return n; }"]
    [(callOf "joined", acc 10), (callOf "joined_name", acc 200)] [(0, 1), (0, 1), (1, 1), (1, 1), (0, 1)] ]

/-- コンパイルエラーを期待する検査 -/
def rejectCases : List ExecCase := [
  -- 関数の外からは参照できない
  { name := "reject_outside", decls := ["int rj_counter() { static int rj_count = 0; rj_count = rj_count + 1; return rj_count; }"], body := ["rj_counter();", "println(\"done\");", "int x = rj_count;", "println(\"{x}\");"]
    expect := [], ending := .reject ["error: ", " --> ", "rj_count"] },
  -- 同じ関数の中で見えている変数と同じ名前では宣言できない
  { name := "reject_same_scope", decls := ["int rj_twice() { static int n = 1; static int n = 2; return n; }"], body := ["println(\"{rj_twice()}\");"]
    expect := [], ending := .reject ["error: ", "Variable 'n' is already declared in this scope"] },
  { name := "reject_enclosing_scope", decls := ["int rj_inner(int d) { static int n = 1; if (d > 0) { static int n = 2; return n; } return n; }"], body := ["println(\"{rj_inner(1)}\");"]
    expect := [], ending := .reject ["error: ", "Variable 'n' is already declared in an enclosing scope"] } ]

end CmVerify.Items.Cm.Life08
