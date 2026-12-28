import CmVerify.Item

/-!
# CM-FLOW-02 のうち、反復の回数でスタックの使用量が増えないことの検査

本体で一時的な値を作るループを300万回まわしても、最後まで動くことを確かめる。
反復ごとに一時的な領域が解放されずに残ると、8バイトずつでも24MBになり、スタックの上限（`boundedStack` が決める8MB）を越えて、異常終了する。
どのループも、実行するまで結果の決まらない関数（`rand`）を呼ぶので、最適化が、CPUの種類によって、反復をまとめたり消したりすることは無い。

`docs/tutorials/ja/basics/control-flow.md` のループの説明に、反復の回数の上限は無い。
-/

namespace CmVerify.Items.Cm.Flow02

/-- 反復の回数 -/
def stackRounds : Nat := 3000000

/-- `for (int i = 0; i < 3000000; i++)` の本体だけを変えるループ（`rand` は負の値を返さないので、途中では終わらない） -/
def stackLoop (name : String) (decls before body : List String) (shown : String) (value : Nat) : ExecCase :=
  { name := s!"stack_{name}", decls := "use libc { int rand(); }" :: decls
    body := before ++ [s!"for (int i = 0; i < {stackRounds}; i++) \{"] ++ (body ++ ["if (rand() < 0) { break; }"]).map ("    " ++ ·) ++
      ["}", s!"println(\"\{{shown}}\");"]
    expect := [.exact (toString value)] }

/-- 0から `stackRounds - 1` までの奇数の個数 -/
def odds : Nat := stackRounds / 2

/-- 本体で作る値の種類ごとの検査 -/
def stackCases : List ExecCase :=
  let point := "struct StackPoint { int x; int y; }"
  let three := "[StackPoint{x: 1, y: 2}, StackPoint{x: 3, y: 4}, StackPoint{x: 5, y: 6}]"
  -- 配列の要素 `1` へ最後に代入するのは、`i` が `stackRounds - 2` のときである
  let element := stackRounds - 2
  [ stackLoop "struct_array_element" [point] [s!"StackPoint[3] ps = {three};"] ["ps[i % 3] = StackPoint{x: i, y: i};"] "ps[1].x" element,
    stackLoop "struct_slice_element" [point] [s!"StackPoint[] ps = {three};"] ["ps[i % 3] = StackPoint{x: i, y: i};"] "ps[1].x" element,
    stackLoop "struct_local" [point] ["int acc = 0;"] ["StackPoint p = StackPoint{x: i % 2, y: 1};", "acc = acc + p.x;"] "acc" odds,
    stackLoop "struct_call" [point, "StackPoint stack_make(int i) { return StackPoint{x: i % 2, y: 1}; }", "int stack_take(StackPoint p) { return p.x; }"]
      ["int acc = 0;"] ["acc = acc + stack_take(stack_make(i));"] "acc" odds,
    stackLoop "union_value" ["typedef StackAny = int | string | double;"] ["int acc = 0;"] ["StackAny u = i;", "if (u is int) { acc = acc + (u as int) % 2; }"] "acc" odds,
    stackLoop "option_value" [] ["int acc = 0;"] ["Option<int> o = Option::Some(i % 2);", "match (o) { Option::Some(v) => { acc = acc + v; } Option::None => { acc = 0; } }"] "acc" odds,
    stackLoop "array_copy" [] ["int[4] a = [1, 2, 3, 4];", "int acc = 0;"] ["int[4] b = a;", "acc = acc + b[i % 4] % 2;"] "acc" odds,
    stackLoop "string_choice" [] ["int acc = 0;"] ["string s = (i % 2 == 0) ? \"ab\" : \"c\";", "acc = acc + s.len();"] "acc" (2 * (stackRounds - odds) + odds),
    stackLoop "interface_pointer" ["interface StackNamed { int id(); }", "struct StackDog { int n; int m; }", "impl StackDog for StackNamed { int id() { return self.n * 10 + self.m; } }"]
      ["int acc = 0;"] ["StackDog d = StackDog{n: 0, m: i % 2};", "StackNamed* k = &d;", "acc = acc + k->id();"] "acc" odds ]

#guard stackCases.length == 9 && (stackRounds - 2) % 3 == 1

end CmVerify.Items.Cm.Flow02
