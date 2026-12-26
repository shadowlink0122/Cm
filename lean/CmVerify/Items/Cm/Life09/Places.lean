import CmVerify.Items.Cm.Life09.Temps

/-!
# 再代入、文を置く場所、デストラクタ、領域を確保しない操作の検査

- 文字列の変数への再代入で、旧い領域が解放されること（`reassign_`）
- 一時の値を作る文を、いろいろな関数と制御の構文の中に置く（`place_`）
- `StringBuilder` と `Vector` の領域が、スコープを抜ける全ての経路で解放されること（`owned_`）
- リテラルと、`clear` の後の `push` などの、領域を新しく確保しない操作（`reuse_`）
- 反復の後も使う値を残す形では、増え続けると判定されること（`control_`。測り方が働いていることの対照）
-/

namespace CmVerify.Items.Cm.Life09

open CmVerify.Gen
open CmVerify.Spec

/-- 文字列の変数 `s` への再代入の形（`s` は、新しい領域で始まる） -/
def reassignForm (name : String) (body : List String) (last : Nat → Nat) (pre : List String := ["string s = a + \"!\";"])
    (post : List String := ["t = s.len() as long;"]) (gain : Nat → Nat := fun _ => 0) : Form :=
  { name, pre, body, post, last, gain, fates := [.overwritten] }

def reassignForms : List Form := [
  reassignForm "reassign_concat" ["s = a + \"?\";"] fun _ => 65,
  -- 3つの反復の回数は、どれも8で割った余りが4なので、最後の長さが同じになる
  reassignForm "reassign_append" ["s = s + \"x\";", "if (i % 8 == 7) { s = a + \"y\"; }"] fun n => if n < 8 then 65 + n else 65 + n % 8,
  reassignForm "reassign_compound" ["s += \"x\";", "if (i % 8 == 7) { s = a + \"y\"; }"] fun n => 65 + n % 8,
  reassignForm "reassign_append_two" ["s = s + \"x\" + \"yz\";", "if (i % 8 == 7) { s = a + \"y\"; }"] fun n => 65 + 3 * (n % 8),
  reassignForm "reassign_prepend" ["s = \"x\" + s;", "if (i % 8 == 7) { s = a + \"y\"; }"] fun n => 65 + n % 8,
  reassignForm "reassign_int" ["s = a + (i % 10);"] (fun _ => 65) ["string s = a + 1;"],
  reassignForm "reassign_branches" ["if (i % 2 == 0) { s = a + \"?\"; } else { s = a + a; }"] fun n => if n % 2 == 1 then 65 else 128,
  reassignForm "reassign_sometimes" ["if (i % 3 == 0) { s = a + \"12\"; }"] fun _ => 66,
  reassignForm "reassign_while" ["int j = 0;", "while (j < 3) { s = a + j; j++; }"] fun _ => 65,
  reassignForm "reassign_two_vars" ["s = a + \"1\";", "u = s + \"2\";"] (fun _ => 65 + 66) ["string s = a + \"!\";", "string u = a + \"?\";"] ["t = (s.len() + u.len()) as long;"],
  reassignForm "reassign_read" ["s = a + i;", "t = t + s.len() as long;"] (fun _ => 0) ["string s = a + \"!\";"] [] fun i => 64 + digits i,
  reassignForm "reassign_compare" ["s = a + i;", "bool k = s == a;", "if (!k) { t = t + 1; }"] (fun _ => 0) ["string s = a + \"!\";"] [] fun _ => 1,
  { (reassignForm "reassign_println" ["s = a + i;", "println(s);"] fun n => 64 + digits (n - 1)).brief with says := fun i => [base ++ toString i] } ]

/-- 2つの文字列の一時の値を足す文（どの場所でも同じ） -/
def placeWork (target : String := "t") : String := s!"{target} = {target} + (a + a).len() as long;"

/-- 文を置く場所の形 -/
def placeForm (name : String) (body : List String) (gain : Nat → Nat) (decls : List String := []) (pre : List String := []) (imports : List String := []) : Form :=
  { name, imports, decls, pre, body, gain, fates := [.temp] }

/-- 局所の変数に一時の値の長さを入れて返す本体 -/
def placeBody : String := "long k = (a + a).len() as long; return k;"

/-- `?` で早期に復帰する関数（`bad` が真のときに、連結の一時の値を作った文の途中で抜ける） -/
def questionDecls : List String := [
  "Result<int, int> life_check(long v, bool bad) { if (bad) { return Result::Err(1); } return Result::Ok(v as int); }",
  "Result<int, int> life_ask(string a, bool bad) { int v = life_check((a + a).len() as long, bad)?; return Result::Ok(v); }" ]

/-- `?` を含む関数を呼び、結果の値を `t` に足す本体 -/
def questionBody (bad : String) : List String := [
  s!"Result<int, int> r = life_ask(a, {bad});",
  "match (r) { Result::Ok(v) => { t = t + v as long; } Result::Err(e) => { t = t + e as long; } }" ]

def placeForms : List Form := [
  placeForm "place_question" (questionBody "false") (fun _ => 128) questionDecls,
  placeForm "place_for_init" ["for (long j = (a + a).len() as long; j < 130; j++) { t = t + 1; }"] fun _ => 2,
  placeForm "place_function" ["t = t + life_function(a);"] (fun _ => 128) ["long life_function(string a) { " ++ placeBody ++ " }"],
  placeForm "place_method" ["t = t + u.weigh(a);"] (fun _ => 128)
    ["struct LifeUnit { int k; }", "impl LifeUnit { long weigh(string a) { " ++ placeBody ++ " } }"] ["LifeUnit u = LifeUnit{k: 1};"],
  placeForm "place_static_method" ["t = t + LifeTool::weigh(a);"] (fun _ => 128)
    ["struct LifeTool { int k; }", "impl LifeTool { static long weigh(string a) { " ++ placeBody ++ " } }"],
  placeForm "place_interface" ["t = t + s.scaled(a);"] (fun _ => 128)
    ["interface LifeScale { long scaled(string a); }", "struct LifeScaled { int k; }", "impl LifeScaled for LifeScale { long scaled(string a) { " ++ placeBody ++ " } }"]
    ["LifeScaled u = LifeScaled{k: 1};", "LifeScale s = u;"],
  placeForm "place_generic" ["t = t + life_generic(i, a);"] (fun _ => 128) ["<T> long life_generic(T v, string a) { " ++ placeBody ++ " }"],
  placeForm "place_constructor" ["LifeMade m(a);", "t = t + m.size;"] (fun _ => 128)
    ["struct LifeMade { long size; }", "impl LifeMade { self(string a) { self.size = (a + a).len() as long; } }"],
  placeForm "place_lambda" ["t = t + g(i);"] (fun i => 128 + i) [] ["long*(int) g = (int x) => { long k = (a + a).len() as long; return k + x as long; };"],
  placeForm "place_recursion" ["t = t + life_down(3, a);"] (fun _ => 128 * 4)
    ["long life_down(int n, string a) { long k = (a + a).len() as long; if (n == 0) { return k; } long rest = life_down(n - 1, a); return k + rest; }"],
  placeForm "place_early_return" ["t = t + life_early(a, i);"] (fun i => if i % 3 == 0 then 128 else 65)
    ["long life_early(string a, int i) { if (i % 3 == 0) { long k = (a + a).len() as long; return k; } long m = (a + \"x\").len() as long; return m; }"],
  placeForm "place_while" ["int j = 0;", "while (j < 3) { " ++ placeWork ++ " j++; }"] fun _ => 384,
  placeForm "place_for" ["for (int j = 0; j < 3; j++) { " ++ placeWork ++ " }"] fun _ => 384,
  placeForm "place_for_in" ["for (int x in xs) { " ++ placeWork ++ " t = t + x as long; }"] (fun _ => 128 * 3 + 6) [] ["int[] xs = [1, 2, 3];"],
  placeForm "place_break" ["for (int j = 0; j < 5; j++) {", "    " ++ placeWork, "    if (j == 2) { break; }", "}"] fun _ => 384,
  placeForm "place_continue" ["for (int j = 0; j < 4; j++) {", "    " ++ placeWork, "    if (j % 2 == 0) { continue; }", "    t = t + (a + \"x\").len() as long;", "}"] fun _ => 128 * 4 + 65 * 2,
  placeForm "place_if" ["if (i % 2 == 0) { " ++ placeWork ++ " } else { t = t + (a + \"x\").len() as long; }"] fun i => if i % 2 == 0 then 128 else 65,
  placeForm "place_switch" ["switch (i % 3) {", "    case(0) { " ++ placeWork ++ " }", "    case(1) { t = t + (a + \"x\").len() as long; }", "    else { t = t + 1; }", "}"]
    fun i => [128, 65, 1][i % 3]?.getD 0,
  placeForm "place_match" ["match (i % 3) {", "    0 => { " ++ placeWork ++ " },", "    _ => { t = t + (a + \"x\").len() as long; }", "}"] fun i => if i % 3 == 0 then 128 else 65,
  placeForm "place_block" ["{ { " ++ placeWork ++ " } }"] fun _ => 128,
  placeForm "place_defer" ["defer { " ++ placeWork ++ " }", "t = t + 1;"] fun _ => 129,
  placeForm "place_must" ["must { " ++ placeWork ++ " }"] fun _ => 128 ]

/-- デストラクタを持つ型の形 -/
def ownedForm (name : String) (body : List String) (gain : Nat → Nat) (decls : List String := []) (pre : List String := []) (last : Nat → Nat := fun _ => 0) (post : List String := []) : Form :=
  { name, decls, pre, body, gain, last, post, fates := [.owned]
    imports := ["std::strings::StringBuilder", "std::collections::Vector"] }

def ownedForms : List Form := [
  ownedForm "owned_builder_loop" ["StringBuilder sb();", "sb.append(a);", "sb.append(a);", "t = t + sb.len();"] fun _ => 128,
  ownedForm "owned_builder_grow" ["StringBuilder sb();", "for (int k = 0; k < 20; k++) { sb.append(a); }", "t = t + sb.len();"] fun _ => 1280,
  ownedForm "owned_builder_function" ["t = t + life_build(a, i);"] (fun i => if i % 2 == 0 then 64 else 128)
    ["long life_build(string a, int i) { StringBuilder sb(); sb.append(a); if (i % 2 == 0) { return sb.len(); } sb.append(a); return sb.len(); }"],
  ownedForm "owned_builder_clear" ["sb.clear();", "sb.append(a);", "sb.append(a);"] (fun _ => 0) [] ["StringBuilder sb();"] (fun _ => 128) ["t = sb.len();"],
  { ownedForm "owned_builder_reassign" ["s = sb.to_string();", "t = t + s.len() as long;"] (fun _ => 64) [] ["StringBuilder sb();", "sb.append(a);", "string s = a + \"1\";"] with fates := [.overwritten] },
  ownedForm "owned_vector_loop" ["Vector<int> v();", "for (int k = 0; k < 40; k++) { v.push(k); }", "t = t + v.len() as long;"] fun _ => 40,
  ownedForm "owned_vector_block" ["{ Vector<long> v(); v.push(5000000001); t = t + v.len() as long; }"] fun _ => 1,
  ownedForm "owned_vector_exits" ["for (int j = 0; j < 4; j++) {", "    Vector<int> v();", "    v.push(j);", "    if (j == 1) { continue; }", "    if (j == 2) { break; }", "    t = t + v.len() as long;", "}"] fun _ => 1,
  ownedForm "owned_vector_nested" ["Vector<Vector<int>> outer();", "Vector<int> v();", "v.push(i);", "outer.push(move v);", "t = t + outer.len() as long;"] fun _ => 1 ]

/-- 領域を新しく確保しない形 -/
def reuseForm (name : String) (body : List String) (gain : Nat → Nat) (pre : List String := []) (last : Nat → Nat := fun _ => 0) (post : List String := []) : Form :=
  { name, pre, body, gain, last, post, fates := [] }

def reuseForms : List Form := [
  reuseForm "reuse_literal" ["string s = \"abc\";", "t = t + s.len() as long;"] fun _ => 3,
  reuseForm "reuse_literal_reassign" ["s = i % 2 == 0 ? \"abc\" : \"de\";", "t = t + s.len() as long;"] (fun i => if i % 2 == 0 then 3 else 2) ["string s = \"\";"],
  reuseForm "reuse_alias" ["string s = a;", "t = t + s.len() as long;"] fun _ => 64,
  reuseForm "reuse_read" ["t = t + a.len() as long + a.byte_len() as long;", "bool k = a == b;", "if (k) { t = t + 1; }", "bool l = a < b;", "if (l) { t = t + 1; }"] (fun _ => 129) ["string b = a + \"x\";"],
  reuseForm "reuse_println" ["println(a);", "println(\"abc\");", "println(i);"] (fun _ => 0),
  reuseForm "reuse_clear_push" ["xs.clear();", "for (int k = 0; k < 40; k++) { xs.push(k + i); }", "t = t + xs[39] as long;"] (fun i => 39 + i) ["int[] xs = [];"],
  reuseForm "reuse_push_pop" ["xs.push(i);", "t = t + xs.pop() as long;"] (fun i => i) ["int[] xs = [];"],
  reuseForm "reuse_push_delete" ["xs.push(i);", "xs.delete(0);", "t = t + xs[0] as long;"] (fun i => i) ["int[] xs = [-1];"],
  reuseForm "reuse_index_write" ["xs[i % 5] = i;", "t = t + xs[i % 5] as long + xs.len() as long;"] (fun i => i + 5) ["int[] xs = [1, 2, 3, 4, 5];"],
  reuseForm "reuse_for_in" ["for (int x in xs) { t = t + x as long; }"] (fun _ => 15) ["int[] xs = [1, 2, 3, 4, 5];"],
  reuseForm "reuse_search" ["t = t + xs.indexOf(3) as long;", "bool k = xs.includes(9);", "if (!k) { t = t + 1; }", "bool e = xs == ys;", "if (e) { t = t + 1; }"] (fun _ => 4)
    ["int[] xs = [1, 2, 3, 4, 5];", "int[] ys = [1, 2, 3, 4, 5];"] ].map fun f =>
  if f.name == "reuse_println" then { f.brief with says := fun i => [base, "abc", toString i] } else f

/-- 反復の後も使う値を残す形（増え続けるのが正しい） -/
def controlForms : List Form := [
  { name := "control_slice", pre := ["string[] kept = [];"], body := ["kept.push(a + i);"]
    post := ["for (int j = 0; j < n; j++) { string w = kept[j]; t = t + w.len() as long; }"]
    fates := [.temp, .stored], last := fun n => ((List.range n).map fun i => 64 + digits i).foldl (· + ·) 0 },
  { name := "control_struct", decls := ["struct LifeKept { string s; long k; }"], pre := ["LifeKept[] kept = [];"], body := ["kept.push(LifeKept{s: a + a, k: i as long});"]
    post := ["for (int j = 0; j < n; j++) { LifeKept w = kept[j]; t = t + w.s.len() as long + w.k; }"]
    fates := [.stored], last := fun n => ((List.range n).map fun i => 128 + i).foldl (· + ·) 0 } ]

end CmVerify.Items.Cm.Life09
