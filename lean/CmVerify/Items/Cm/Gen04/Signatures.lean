import CmVerify.Gen.Generic.Build
import CmVerify.Gen.Generic.Keep

/-!
# CM-GEN-04 の、関数ポインタの仮引数を持つジェネリック関数の検査

`U*(T)` の仮引数へ、名前の付いた関数、ラムダ、関数ポインタの変数を渡す。

- 値に応じた結果を見るために、次の関数を使う
  - `tell_<型>`: 値を文字列にする（`string*(T)`）
  - `pick_<型>`: 番号から値を作る（`T*(int)`）
- `call_`: 関数を1回呼ぶ（渡すものと、型引数を明示するかどうかを変える）
- `map_`、`fold_`、`compose_`、`repeat_`、`one_of_`、`relay_`: スライスへの適用、畳み込み、合成、繰り返し、2つの関数からの選択、別のジェネリック関数への受け渡し
- `step_`: ジェネリック構造体の、関数ポインタのフィールド（ローカル変数へ移してから呼ぶ）
- `example_`: チュートリアルの例
-/

namespace CmVerify.Items.Cm.Gen04

open CmVerify.Gen
open CmVerify.Gen.Generic

/-- 値を文字列にする関数 -/
def tellDecl (k : Kind) : String := fn s!"string tell_{k.tag}({k.ty} v)" [s!"return \"{k.view "v"}\";"]

/-- 番号から値を作る関数（`5` と `6` のほかは、番号 `7` の値） -/
def pickDecl (k : Kind) : String := fn s!"{k.ty} pick_{k.tag}(int n)" [s!"if (n == 5) \{ return {k.lit 5}; }", s!"if (n == 6) \{ return {k.lit 6}; }", s!"return {k.lit 7};"]

private def signed (name : String) (k : Kind) (decls body expect : List String) : ExecCase :=
  written s!"{name}_{k.tag}" (dedup (k.uses ++ [keepDecl k] ++ decls)) body expect

private def callOnce : String := "<T, U> U call_once(T v, U*(T) f) { return f(v); }"

/-- `T` に置く検査（結果は、値の文字列） -/
def inputCases (k : Kind) : List ExecCase :=
  let tell := tellDecl k
  let lambda := s!"({k.ty} v) => \"{k.view "v"}\""
  let once := fun (name arg : String) (before : List String) => signed name k [tell, callOnce] (before ++ [s!"string r = call_once({kept k 5}, {arg});", say "{r}"]) [k.shown 5]
  [once "call_named" s!"tell_{k.tag}" [], once "call_lambda" lambda [], once "call_held" "g" [s!"const string*({k.ty}) g = tell_{k.tag};"],
    signed "call_given" k [tell, callOnce] [s!"string r = call_once<{k.ty}, string>({kept k 5}, tell_{k.tag});", say "{r}"] [k.shown 5],
    signed "map" k [tell, fn "<T, U> U[] map_all(T[] xs, U*(T) f)" ["U[] out = [];", "for (int i = 0; i < xs.len(); i++) { out.push(f(xs[i])); }", "return out;"]]
      [s!"{k.ty}[] xs = [];", s!"xs.push({kept k 5});", s!"xs.push({kept k 7});", s!"xs.push({kept k 6});", s!"string[] r = map_all(xs, tell_{k.tag});", say "{r.len()} {r[0]} {r[1]} {r[2]}"] [s!"3 {k.shown 5} {k.shown 7} {k.shown 6}"],
    signed "fold" k [fn s!"string join_{k.tag}(string s, {k.ty} v)" [s!"return \"\{s}<{k.view "v"}>\";"], fn "<T, U> U fold_all(T[] xs, U start, U*(U, T) f)" ["U acc = start;", "for (int i = 0; i < xs.len(); i++) { acc = f(acc, xs[i]); }", "return acc;"]]
      [s!"{k.ty}[] xs = [];", s!"xs.push({kept k 5});", s!"xs.push({kept k 6});", "string start = \"s\";", s!"string r = fold_all(xs, start, join_{k.tag});", say "{r}"] [s!"s<{k.shown 5}><{k.shown 6}>"],
    signed "relay" k [tell, callOnce, "<T, U> U call_later(T v, U*(T) f) { return call_once(v, f); }"] [s!"string r = call_later({kept k 6}, tell_{k.tag});", say "{r}"] [k.shown 6]]

/-- `U` に置く検査（番号から値を作る） -/
def outputCases (k : Kind) : List ExecCase :=
  let pick := pickDecl k
  let see := [say (k.view "r")]
  [signed "give_named" k [pick, callOnce] ([s!"{k.ty} r = call_once(5, pick_{k.tag});"] ++ see) [k.shown 5],
    signed "give_lambda" k [callOnce] ([s!"{k.ty} r = call_once(5, (int n) => \{ {k.ty} m = {k.lit 6}; return m; });"] ++ see) [k.shown 6],
    signed "give_map" k [pick, fn "<T, U> U[] map_all(T[] xs, U*(T) f)" ["U[] out = [];", "for (int i = 0; i < xs.len(); i++) { out.push(f(xs[i])); }", "return out;"]]
      [s!"int[] xs = [6, 9, 5];", s!"{k.ty}[] r = map_all(xs, pick_{k.tag});", s!"{k.ty} a = r[0];", s!"{k.ty} b = r[1];", s!"{k.ty} c = r[2];", say (k.view "a"), say (k.view "b"), say (k.view "c")] [k.shown 6, k.shown 7, k.shown 5]]

/-- `T` と `U` の両方に置く検査 -/
def bothCases (k : Kind) : List ExecCase :=
  let pick := pickDecl k
  let tell := tellDecl k
  let see := [say (k.view "r")]
  let same := fn s!"{k.ty} same_{k.tag}({k.ty} v)" ["return v;"]
  let next := fn s!"{k.ty} fixed_{k.tag}({k.ty} v)" [s!"return {k.lit 7};"]
  [signed "compose" k [pick, tell, "<A, B, C> C compose(A a, B*(A) f, C*(B) g) { return g(f(a)); }"] [s!"string r = compose(6, pick_{k.tag}, tell_{k.tag});", say "{r}"] [k.shown 6],
    signed "repeat" k [same, next, fn "<T> T repeat(T v, T*(T) f, int n)" ["T r = v;", "for (int i = 0; i < n; i++) { r = f(r); }", "return r;"]]
      ([s!"{k.ty} r = repeat({kept k 5}, same_{k.tag}, 3);"] ++ see ++ [s!"{k.ty} s = repeat({kept k 5}, fixed_{k.tag}, 2);", say (k.view "s"), s!"{k.ty} t = repeat({kept k 6}, fixed_{k.tag}, 0);", say (k.view "t")]) [k.shown 5, k.shown 7, k.shown 6],
    signed "one_of" k [same, next, "<T> T one_of(bool c, T*(T) f, T*(T) g, T v) { return c ? f(v) : g(v); }"]
      ([s!"{k.ty} r = one_of(true, same_{k.tag}, fixed_{k.tag}, {kept k 5});"] ++ see ++ [s!"{k.ty} s = one_of(false, same_{k.tag}, fixed_{k.tag}, {kept k 5});", say (k.view "s")]) [k.shown 5, k.shown 7],
    signed "step" k [same, next, "struct Step<U> { int id; U*(U) f; U last; }", fn "impl<U> Step<U>" ["void go(U v) { const U*(U) g = self.f; self.last = g(v); self.id = self.id + 1; }"]]
      [s!"Step<{k.ty}> s;", "s.id = 40;", s!"s.f = same_{k.tag};", s!"s.go({kept k 5});", s!"{k.ty} a = s.last;", say (k.view "a"), s!"s.f = fixed_{k.tag};", s!"s.go({kept k 5});", s!"{k.ty} b = s.last;", say (k.view "b"), say "{s.id}"] [k.shown 5, k.shown 7, "42"]]

/-- チュートリアルの例 -/
def exampleCases : List ExecCase := [
  written "example_mapv" [fn "<T, U> U[] mapv(T[] xs, U*(T) f)" ["U[] out = [];", "for (int i = 0; i < xs.len(); i++) {", "    out.push(f(xs[i]));", "}", "return out;"]]
    ["int[] xs = [1, 2, 3];", "double[] ds = mapv(xs, (int x) => x * 0.5);", say "{ds[0]} {ds[1]} {ds[2]}", "double[] es = mapv<int, double>(xs, (int x) => x * 0.25);", say "{es[0]} {es[1]} {es[2]}"] ["0.5 1 1.5", "0.25 0.5 0.75"] ]

end CmVerify.Items.Cm.Gen04
