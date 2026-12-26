import CmVerify.Items.Cm.Mem02.Sub

/-!
# CM-MEM-02 の、配列を値で受け渡す検査

固定長配列の仮引数と戻り値が、複製であることを確かめる。

- `param_`: 関数が、受け取った配列の全ての要素を読み、1つの要素へ書いて、もう1回読む。呼び出した側の配列は変わらない
- `return_local_`: 関数が、ローカル変数の配列の全ての要素へ書いて返す。受け取った配列を書き換えても、もう1回呼んだ結果は変わらない
- `return_echo_`: 関数が、受け取った配列をそのまま返す。戻り値を書き換えても、渡した配列は変わらず、渡した配列を書き換えても、戻り値は変わらない
- `return_global_`: 関数が、グローバル変数の配列を返す。戻り値を書き換えても、グローバル変数は変わらず、グローバル変数を書き換えても、戻り値は変わらない
- `at_`: 関数が、配列と添字を受け取って、その要素を返す（添字は、仮引数の値である）
- `put_`: 関数が、配列と添字と値を受け取って、その要素へ書いた配列を返す。渡した配列は変わらない

関数の名前は、検査ごとに違う名前にする。
-/

namespace CmVerify.Items.Cm.Mem02

open CmVerify.Gen
open CmVerify.Spec

/-- 関数の宣言（`head` は、`{` の前まで） -/
def fnDecl (head : String) (body : List String) : String :=
  "\n".intercalate ([head ++ " {"] ++ indent body ++ ["}"])

/-- 添字の仮引数の並び（`int i0, int i1`） -/
def indexParams (rank : Nat) : String := ", ".intercalate ((List.range rank).map fun k => s!"int i{k}")

/-- 添字の仮引数の名前の並び -/
def indexNames (rank : Nat) : List String := (List.range rank).map fun k => s!"i{k}"

/-- 関数が、受け取った配列を読み、1つの要素へ書く。呼び出した側の配列は変わらない -/
def paramCase (e : Elem) (sh : Shape) : ExecCase :=
  let name := s!"param_{e.tag}_{sh.tag}"
  let ty := arrayTy e sh
  let idx := midIndex sh
  let a0 := filled e sh
  let k := otherCode e (a0.get? idx |>.getD none) (sh.count + 6)
  let a1 := (a0.set? idx (some k)).getD a0
  let fn := s!"take_{name}"
  { name
    imports := ["std::io::print"]
    decls := e.decls ++ sh.decls ++ [
      fnDecl s!"void {fn}({ty} m)" (
        dumpLoop "p" e sh "m" ++ [s!"{access "m" (idx.map toString)} = {e.gen (toString k)};"] ++ dumpLoop "q" e sh "m") ]
    body := [s!"{ty} a;"] ++ fillLoop "w" e sh "a" ++ [s!"{fn}(a);"] ++ dumpLoop "r" e sh "a"
    expect :=
      dumpLines e a0 "関数が受け取った配列" ++ dumpLines e a1 "関数の中で書き換えた後の配列" ++
      dumpLines e a0 "関数が書き換えた後の、呼び出した側の配列" }

/-- 関数が、ローカル変数の配列の全ての要素へ書いて返す -/
def returnLocalCase (e : Elem) (sh : Shape) : ExecCase :=
  let name := s!"return_local_{e.tag}_{sh.tag}"
  let ty := arrayTy e sh
  let idx := midIndex sh
  let a0 := filled e sh
  let k := otherCode e (a0.get? idx |>.getD none) (sh.count + 6)
  let a1 := (a0.set? idx (some k)).getD a0
  let fn := s!"make_{name}"
  { name
    imports := ["std::io::print"]
    decls := e.decls ++ sh.decls ++ [
      fnDecl s!"{ty} {fn}()" ([s!"{ty} made;"] ++ fillLoop "w" e sh "made" ++ ["return made;"]) ]
    body := [s!"{ty} a = {fn}();"] ++ dumpLoop "p" e sh "a" ++
      [s!"{access "a" (idx.map toString)} = {e.gen (toString k)};", s!"{ty} b = {fn}();"] ++
      dumpLoop "q" e sh "b" ++ dumpLoop "r" e sh "a"
    expect :=
      dumpLines e a0 "関数が返した配列" ++ dumpLines e a0 "もう1回呼んで受け取った配列" ++
      dumpLines e a1 "書き換えた後の、最初に受け取った配列" }

/-- 関数が、受け取った配列をそのまま返す -/
def returnEchoCase (e : Elem) (sh : Shape) : ExecCase :=
  let name := s!"return_echo_{e.tag}_{sh.tag}"
  let ty := arrayTy e sh
  let idx1 := lastIndex sh
  let idx2 := firstIndex sh
  let a0 := filled e sh
  let k1 := otherCode e (a0.get? idx1 |>.getD none) (sh.count + 6)
  let k2 := otherCode e (a0.get? idx2 |>.getD none) (sh.count + 11)
  let b1 := (a0.set? idx1 (some k1)).getD a0
  let a2 := (a0.set? idx2 (some k2)).getD a0
  let fn := s!"echo_{name}"
  { name
    imports := ["std::io::print"]
    decls := e.decls ++ sh.decls ++ [fnDecl s!"{ty} {fn}({ty} m)" ["return m;"]]
    body := [s!"{ty} a;"] ++ fillLoop "w" e sh "a" ++
      [s!"{ty} b = {fn}(a);", s!"{access "b" (idx1.map toString)} = {e.gen (toString k1)};"] ++
      dumpLoop "p" e sh "a" ++ dumpLoop "q" e sh "b" ++
      [s!"{access "a" (idx2.map toString)} = {e.gen (toString k2)};"] ++
      dumpLoop "r" e sh "b" ++ dumpLoop "t" e sh "a"
    expect :=
      dumpLines e a0 "戻り値を書き換えた後の、渡した配列" ++ dumpLines e b1 "書き換えた後の戻り値" ++
      dumpLines e b1 "渡した配列を書き換えた後の、戻り値" ++ dumpLines e a2 "書き換えた後の、渡した配列" }

/-- 関数が、グローバル変数の配列を返す -/
def returnGlobalCase (e : Elem) (sh : Shape) : ExecCase :=
  let name := s!"return_global_{e.tag}_{sh.tag}"
  let ty := arrayTy e sh
  let idx1 := lastIndex sh
  let idx2 := firstIndex sh
  let g0 := filled e sh globalShift
  let k1 := otherCode e (g0.get? idx1 |>.getD none) (sh.count + globalShift + 6)
  let k2 := otherCode e (g0.get? idx2 |>.getD none) (sh.count + globalShift + 11)
  let b1 := (g0.set? idx1 (some k1)).getD g0
  let g2 := (g0.set? idx2 (some k2)).getD g0
  let fn := s!"current_{name}"
  let g := s!"g_{name}"
  { name
    imports := ["std::io::print"]
    decls := e.decls ++ sh.decls ++ [s!"{ty} {g} = {fullLiteral e sh g0};", fnDecl s!"{ty} {fn}()" [s!"return {g};"]]
    body := [s!"{ty} b = {fn}();", s!"{access "b" (idx1.map toString)} = {e.gen (toString k1)};"] ++
      dumpLoop "p" e sh g ++ dumpLoop "q" e sh "b" ++
      [s!"{access g (idx2.map toString)} = {e.gen (toString k2)};"] ++
      dumpLoop "r" e sh "b" ++ dumpLoop "t" e sh g
    expect :=
      dumpLines e g0 "戻り値を書き換えた後の、グローバル変数" ++ dumpLines e b1 "書き換えた後の戻り値" ++
      dumpLines e b1 "グローバル変数を書き換えた後の、戻り値" ++ dumpLines e g2 "書き換えた後の、グローバル変数" }

/-- 関数が、配列と添字を受け取って、その要素を返す -/
def atCase (e : Elem) (sh : Shape) : ExecCase :=
  let name := s!"at_{e.tag}_{sh.tag}"
  let ty := arrayTy e sh
  let fn := s!"at_{name}"
  let vars := loopVars "r" sh.rank
  let outer := vars.dropLast
  let last := sh.sizes.getLast?.getD 1
  let v := vars.getLast?.getD "r"
  let call (idx : List String) : String := s!"{fn}(a, {", ".intercalate idx})"
  let row :=
    (if last > 1 then
      [s!"for (int {v} = 0; {v} < {last - 1}; {v}++) \{", s!"    {e.ty} got = {call vars};",
       "    " ++ printPart (e.render "got" ++ " "), "}"]
     else []) ++
    [s!"{e.ty} tail = {call (outer ++ [toString (last - 1)])};", printLine (e.render "tail")]
  { name
    imports := ["std::io::print"]
    decls := e.decls ++ sh.decls ++ [
      fnDecl s!"{e.ty} {fn}({ty} m, {indexParams sh.rank})" [s!"return {access "m" (indexNames sh.rank)};"] ]
    body := [s!"{ty} a;"] ++ fillLoop "w" e sh "a" ++ loops outer sh.sizes.dropLast row
    expect := dumpLines e (filled e sh) "関数が、仮引数の添字で読んだ要素" }

/-- 関数が、配列と添字と値を受け取って、その要素へ書いた配列を返す -/
def putCase (e : Elem) (sh : Shape) : ExecCase :=
  let name := s!"put_{e.tag}_{sh.tag}"
  let ty := arrayTy e sh
  let idx := midIndex sh
  let a0 := filled e sh
  let k := otherCode e (a0.get? idx |>.getD none) (sh.count + 6)
  let b1 := (a0.set? idx (some k)).getD a0
  let fn := s!"put_{name}"
  { name
    imports := ["std::io::print"]
    decls := e.decls ++ sh.decls ++ [
      fnDecl s!"{ty} {fn}({ty} m, {indexParams sh.rank}, {e.ty} v)" [
        s!"{access "m" (indexNames sh.rank)} = v;", "return m;" ] ]
    body := [s!"{ty} a;"] ++ fillLoop "w" e sh "a" ++
      [s!"{ty} b = {fn}(a, {", ".intercalate (idx.map toString)}, {e.gen (toString k)});"] ++
      dumpLoop "p" e sh "a" ++ dumpLoop "q" e sh "b"
    expect :=
      dumpLines e a0 "関数へ渡した配列" ++ dumpLines e b1 "関数が、仮引数の添字の要素へ書いて返した配列" }

-- 関数の宣言の例
#guard (returnEchoCase .long (Shape.plain [4, 3])).decls.getLast? == some
  "long[4][3] echo_return_echo_long_4x3(long[4][3] m) {\n    return m;\n}"
#guard (atCase .int (Shape.plain [4, 3])).decls.getLast? == some
  "int at_at_int_4x3(int[4][3] m, int i0, int i1) {\n    return m[i0][i1];\n}"
#guard (putCase .int (Shape.plain [4, 3])).decls.getLast? == some
  "int[4][3] put_put_int_4x3(int[4][3] m, int i0, int i1, int v) {\n    m[i0][i1] = v;\n    return m;\n}"
#guard midIndex (Shape.plain [4, 3]) == [1, 2] && midIndex (Shape.plain [2, 3, 5]) == [2, 1, 1]

end CmVerify.Items.Cm.Mem02
