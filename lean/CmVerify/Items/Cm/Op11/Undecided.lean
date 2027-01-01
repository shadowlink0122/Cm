import CmVerify.Item

/-!
# CM-OP-11 の、`bool` でない条件の三項演算子

三項演算子の条件に `bool` でない値を書いたときの扱いを定めた文書は無い。
関係する規則からは、次のどちらかになる。

- `bool` への暗黙の変換は無い（`docs/design/CANONICAL_SPEC.md` の10.3節）ので、型エラーになる
- `as bool` と同じく（同じ文書の10.12節）、`0` でない値を真とする

どちらでもよいことにして、コンパイラが診断を出して拒否するか、受理するなら `0` のときだけ偽の枝を選ぶことを確かめる（`ExecCase.undecided`）。
-/

namespace CmVerify.Items.Cm.Op11

open CmVerify.Gen

/-- `int` の条件の値（`0`、`1`、`1` のほかの正の値、負の値、下位8ビットが `0` の値） -/
def condInts : List Int := [0, 1, 2, -1, 256]

/-- `int` のほかの条件の型と、真になる値、偽になる値 -/
def condTypes : List (String × String × String) := [
  ("tiny", "2", "0"), ("utiny", "2", "0"), ("short", "2", "0"), ("ushort", "2", "0"), ("uint", "2", "0"),
  ("long", "2", "0"), ("ulong", "2", "0"), ("isize", "2", "0"), ("usize", "2", "0"),
  ("char", "'A'", "'\\0'"), ("float", "2.5", "0.0"), ("double", "2.5", "0.0") ]

/-- `bool` でない条件の三項演算子の検査 -/
def undecidedCases : List ExecCase :=
  [ .undecided "cond_int" ["int pick_int(int n) { return n ? 10 : 20; }"]
      (condInts.map fun v => "println(\"{pick_int(" ++ toString v ++ ")}\");")
      (condInts.map fun v => .exact (if v == 0 then "20" else "10") s!"{v} ? 10 : 20"),
    .undecided "cond_int_literal" [] ["int x = 2 ? 10 : 20;", "int y = 0 ? 10 : 20;", "println(\"{x} {y}\");"] [.exact "10 20"],
    .undecided "cond_int_local" [] ["int n = 2;", "int x = n ? 10 : 20;", "println(\"{x}\");"] [.exact "10"] ] ++
  condTypes.map fun (ty, yes, no) =>
    .undecided s!"cond_{ty}" [s!"int pick_{ty}({ty} n) \{ return n ? 10 : 20; }"]
      [s!"{ty} a = {yes};", s!"{ty} b = {no};", s!"int x = pick_{ty}(a);", s!"int y = pick_{ty}(b);", "println(\"{x} {y}\");"]
      [.exact "10 20"]

/-- 同じ条件に `as bool` を書くと、受理されて、`0` のときだけ偽の枝を選ぶ検査 -/
def boolCondition : ExecCase :=
  { name := "cond_as_bool"
    decls := ["int pick_as_bool(int n) { return (n as bool) ? 10 : 20; }"]
    body := condInts.map fun v => "println(\"{pick_as_bool(" ++ toString v ++ ")}\");"
    expect := condInts.map fun v => .exact (if v == 0 then "20" else "10") s!"({v} as bool) ? 10 : 20" }

#guard undecidedCases.length == 15

end CmVerify.Items.Cm.Op11
