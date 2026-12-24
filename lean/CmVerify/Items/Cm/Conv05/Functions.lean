import CmVerify.Items.Cm.Conv05.Types

/-!
# CM-CONV-05 の、変換だけを行う関数

変換だけを行う小さな関数を作り、全ての入力についての証明の対象と、実行の照合の両方に使う。

- 証明: 関数のIRが、全ての引数の値について、`CmVerify/Spec/Enum.lean` の定義と同じ値を返すことを確かめる
  - enumの仮引数は、IRでは `i32` である
  - どのバリアントの値でもない引数については、未定義の動作にならず、止まらず、何も出力しないことだけを確かめる
- 実行の照合: 値の配列をループで回して関数を呼び、結果を1行ずつ出力する

関数の形は次のとおりである。

- `to_<型>_<enum>`: enumの値を `as` で整数の型へ変換する
- `ret_<型>_<enum>`、`init_<型>_<enum>`、`assign_<型>_<enum>`、`arg_<型>_<enum>`: `as` を書かずに、`return`、初期化、代入、実引数で `int` と `long` へ変換する
- `from_<型>_<enum>`: 整数を `as` でenumへ変換する
- `imp_ret_<enum>`、`imp_init_<enum>`、`imp_assign_<enum>`、`imp_arg_<enum>`: `as` を書かずに、`int` の値をenumへ変換する
- `round_int_<enum>`、`round_long_<enum>`、`round_enum_<enum>`: 変換して、元の型へ戻す
- `add_<enum>`、`lt_<enum>`、`eq_int_<enum>`、`gt_int_<enum>`: enumの値を、算術と比較の被演算子にする
- `const_<バリアント>_<型>_<enum>`、`ret_const_<バリアント>_<型>_<enum>`: バリアントの名前を直接書いて変換する
- `const_from_<バリアント>_<enum>`、`const_imp_<バリアント>_<enum>`: 整数のリテラルをenumへ変換する
-/

namespace CmVerify.Items.Cm.Conv05

open CmVerify.Gen
open CmVerify.Spec

/-- 関数の仮引数の種類 -/
inductive Param where
  /-- 対象のenumの値 -/
  | enum
  /-- 整数の値 -/
  | int (t : IntTy)
  deriving BEq, Inhabited

/-- 関数の戻り値の種類 -/
inductive Ret where
  /-- 整数の値 -/
  | int (t : IntTy)
  /-- 対象のenumの値（`as int` を付けて出力する） -/
  | enum
  /-- `bool` の値 -/
  | bool
  deriving BEq, Inhabited

/-- 変換だけを行う関数 -/
structure Fn where
  /-- 関数の名前（組み合わせの名前にもなる） -/
  name : String
  e : EnumDecl
  /-- 関数の定義と、それが使う宣言（enumの宣言を除く） -/
  source : List String
  params : List Param
  ret : Ret
  /-- 定理の、値を規定しないかどうかのLeanの式（引数は `x0`、`x1`） -/
  unspecTerm : String
  /-- 定理の、値のLeanの式 -/
  valTerm : String
  /-- 引数の値（enumの仮引数はバリアントの値、整数の仮引数はその値）と説明から、期待する行を作る -/
  line : List Int → String → Line
  /-- 実行の照合で渡す引数の値の組 -/
  inputs : List (List Int)
  deriving Inhabited

/-- 定理に書く、enumの値から整数への変換 -/
def toTerm (e : EnumDecl) (wd : Nat) (x : String) : String := s!"(Spec.Enum.toInt {e.bitsTerm} {wd} {x})"

/-- 定理に書く、整数からenumの値への変換 -/
def ofTerm (e : EnumDecl) (s : Bool) (x : String) : String := s!"(Spec.Enum.ofInt {e.bitsTerm} {s} {x})"

/-- `int` の値のビット列 -/
def i32 (v : Int) : BitVec 32 := BitVec.ofInt 32 v

/-- 引数が1つのときの値 -/
def arg0 (args : List Int) : Int := args.headD 0

/-- 引数が2つのときの、2つ目の値 -/
def arg1 (args : List Int) : Int := (args.drop 1).headD 0

/-- enumの値を、`as` で整数の型へ変換する関数 -/
def toFn (e : EnumDecl) (t : IntTy) : Fn :=
  let name := s!"to_{t.name}_{e.tag}"
  { name, e
    source := [s!"{t.name} {name}({e.ty} d) \{ return d as {t.name}; }"]
    params := [.enum], ret := .int t
    unspecTerm := s!"{toTerm e t.width "x0"}.unspec"
    valTerm := s!"{toTerm e t.width "x0"}.val"
    line := fun args what => lineOf t (toRes e t (arg0 args)) what
    inputs := e.values.map fun v => [v] }

/-- `as` を書かずに整数の型へ変換する関数（`body` は、仮引数 `d` を型 `t` の値にして返す文の並び） -/
def implicitFn (kind : String) (e : EnumDecl) (t : IntTy) (extra : List String) (body : String) : Fn :=
  let name := s!"{kind}_{t.name}_{e.tag}"
  { name, e
    source := extra ++ [s!"{t.name} {name}({e.ty} d) \{ {body} }"]
    params := [.enum], ret := .int t
    unspecTerm := s!"{toTerm e t.width "x0"}.unspec"
    valTerm := s!"{toTerm e t.width "x0"}.val"
    line := fun args what => lineOf t (toRes e t (arg0 args)) what
    inputs := e.values.map fun v => [v] }

/-- enumの値を、型が `t` の関数の `return` に書く -/
def retFn (e : EnumDecl) (t : IntTy) : Fn := implicitFn "ret" e t [] "return d;"

/-- enumの値で、型が `t` のローカル変数を初期化する -/
def initFn (e : EnumDecl) (t : IntTy) : Fn := implicitFn "init" e t [] s!"{t.name} x = d; return x;"

/-- enumの値を、型が `t` のローカル変数へ代入する -/
def assignFn (e : EnumDecl) (t : IntTy) : Fn := implicitFn "assign" e t [] s!"{t.name} x = 0; x = d; return x;"

/-- enumの値を、型が `t` の仮引数へ渡す -/
def argFn (e : EnumDecl) (t : IntTy) : Fn :=
  implicitFn "arg" e t [s!"{t.name} take_{t.name}({t.name} n) \{ return n; }"] s!"return take_{t.name}(d);"

/-- 整数からenumへ変換する関数（結果は、呼び出した側で `int` へ変換して出力する） -/
def intoFn (name : String) (e : EnumDecl) (t : IntTy) (extra : List String) (body : String) : Fn :=
  { name, e
    source := extra ++ [s!"{e.ty} {name}({t.name} n) \{ {body} }"]
    params := [.int t], ret := .enum
    unspecTerm := s!"{ofTerm e t.signed "x0"}.unspec"
    valTerm := s!"{ofTerm e t.signed "x0"}.val"
    line := fun args what => lineOf .int (roundRes e t .int (arg0 args)) what
    inputs := (membersIn e t).map fun m => [m.2] }

/-- 整数を、`as` でenumへ変換する関数 -/
def fromFn (e : EnumDecl) (t : IntTy) : Fn :=
  intoFn s!"from_{t.name}_{e.tag}" e t [] s!"return n as {e.ty};"

/-- `int` の値を、戻り値の型がenumの関数の `return` に書く -/
def impRetFn (e : EnumDecl) : Fn := intoFn s!"imp_ret_{e.tag}" e .int [] "return n;"

/-- `int` の値で、enumのローカル変数を初期化する -/
def impInitFn (e : EnumDecl) : Fn := intoFn s!"imp_init_{e.tag}" e .int [] s!"{e.ty} d = n; return d;"

/-- `int` の値を、enumのローカル変数へ代入する -/
def impAssignFn (e : EnumDecl) : Fn :=
  let first := e.variant (e.names.headD "")
  intoFn s!"imp_assign_{e.tag}" e .int [] s!"{e.ty} d = {first}; d = n; return d;"

/-- `int` の値を、enumの仮引数へ渡す -/
def impArgFn (e : EnumDecl) : Fn :=
  intoFn s!"imp_arg_{e.tag}" e .int [s!"{e.ty} same_{e.tag}({e.ty} d) \{ return d; }"] s!"return same_{e.tag}(n);"

/-- 型 `t` の値をenumへ変換して、同じ型へ戻す関数 -/
def roundFn (e : EnumDecl) (t : IntTy) : Fn :=
  let name := s!"round_{t.name}_{e.tag}"
  let first := ofTerm e t.signed "x0"
  let second := toTerm e t.width s!"{first}.val"
  { name, e
    source := [s!"{t.name} {name}({t.name} n) \{ return (n as {e.ty}) as {t.name}; }"]
    params := [.int t], ret := .int t
    unspecTerm := s!"({first}.unspec || {second}.unspec)"
    valTerm := s!"{second}.val"
    line := fun args what => lineOf t (roundRes e t t (arg0 args)) what
    inputs := (membersIn e t).map fun m => [m.2] }

/-- enumの値を `int` へ変換して、enumへ戻す関数 -/
def roundEnumFn (e : EnumDecl) : Fn :=
  let name := s!"round_enum_{e.tag}"
  let first := toTerm e 32 "x0"
  let second := ofTerm e true s!"{first}.val"
  { name, e
    source := [s!"{e.ty} {name}({e.ty} d) \{ return (d as int) as {e.ty}; }"]
    params := [.enum], ret := .enum
    unspecTerm := s!"({first}.unspec || {second}.unspec)"
    valTerm := s!"{second}.val"
    line := fun args what =>
      let a := toRes e .int (arg0 args)
      let b := Spec.Enum.ofInt e.bits true a.val
      lineOf .int (after a (after b (Spec.Enum.toInt e.bits 32 b.val))) what
    inputs := e.values.map fun v => [v] }

/-- 足す値（あふれない範囲の値） -/
def addends : List Int := [0, 1, -1, 1000, -1000]

/-- enumの値と `int` の値を足す関数（enumの値は `int` として読まれる） -/
def addFn (e : EnumDecl) : Fn :=
  let name := s!"add_{e.tag}"
  let a := toTerm e 32 "x0"
  let sum := s!"(Spec.Int.binop .add true {a}.val x1)"
  { name, e
    source := [s!"int {name}({e.ty} d, int n) \{ return d + n; }"]
    params := [.enum, .int .int], ret := .int .int
    unspecTerm := s!"({a}.unspec || {sum}.unspec)"
    valTerm := s!"{sum}.val"
    line := fun args what =>
      let x := toRes e .int (arg0 args)
      lineOf .int (after x (Spec.Int.binop .add true x.val (i32 (arg1 args)))) what
    inputs := e.values.flatMap fun v => addends.map fun n => [v, n] }

/-- enumの値どうしを比べる関数（`int` の値として比べる） -/
def cmpFn (e : EnumDecl) (op : CmpOp) : Fn :=
  let name := s!"{op.name}_{e.tag}"
  let a := toTerm e 32 "x0"
  let b := toTerm e 32 "x1"
  { name, e
    source := [s!"bool {name}({e.ty} a, {e.ty} b) \{ return a {op.symbol} b; }"]
    params := [.enum, .enum], ret := .bool
    unspecTerm := s!"({a}.unspec || {b}.unspec)"
    valTerm := s!"(Spec.Int.ofBool 8 (Spec.Int.cmp .{op.name} true {a}.val {b}.val))"
    line := fun args what =>
      let x := toRes e .int (arg0 args)
      let y := toRes e .int (arg1 args)
      boolLine (x.unspec || y.unspec) (Spec.Int.cmp op true x.val y.val) what
    inputs := e.values.flatMap fun v => e.values.map fun w => [v, w] }

/-- enumの値と `int` の値を比べる関数 -/
def cmpIntFn (e : EnumDecl) (op : CmpOp) : Fn :=
  let name := s!"{op.name}_int_{e.tag}"
  let a := toTerm e 32 "x0"
  -- バリアントの値と、その前後の値と比べる
  let others := dedup (e.values.flatMap fun v => [v - 1, v, v + 1]) |>.filter (inType .int)
  { name, e
    source := [s!"bool {name}({e.ty} d, int n) \{ return d {op.symbol} n; }"]
    params := [.enum, .int .int], ret := .bool
    unspecTerm := s!"{a}.unspec"
    valTerm := s!"(Spec.Int.ofBool 8 (Spec.Int.cmp .{op.name} true {a}.val x1))"
    line := fun args what =>
      let x := toRes e .int (arg0 args)
      boolLine x.unspec (Spec.Int.cmp op true x.val (i32 (arg1 args))) what
    inputs := e.values.flatMap fun v => others.map fun n => [v, n] }

/-- バリアントの名前を、`as` で整数の型へ変換して返す関数 -/
def constFn (e : EnumDecl) (m : String × Int) (t : IntTy) : Fn :=
  let name := s!"const_{m.1.toLower}_{t.name}_{e.tag}"
  let x := s!"({(i32 m.2).toNat}#32)"
  { name, e
    source := [s!"{t.name} {name}() \{ return {e.variant m.1} as {t.name}; }"]
    params := [], ret := .int t
    unspecTerm := s!"{toTerm e t.width x}.unspec"
    valTerm := s!"{toTerm e t.width x}.val"
    line := fun _ what => lineOf t (toRes e t m.2) what
    inputs := [[]] }

/-- バリアントの名前を、`as` を書かずに、型が `t` の関数の `return` に書く関数 -/
def constRetFn (e : EnumDecl) (m : String × Int) (t : IntTy) : Fn :=
  let name := s!"ret_const_{m.1.toLower}_{t.name}_{e.tag}"
  let x := s!"({(i32 m.2).toNat}#32)"
  { name, e
    source := [s!"{t.name} {name}() \{ return {e.variant m.1}; }"]
    params := [], ret := .int t
    unspecTerm := s!"{toTerm e t.width x}.unspec"
    valTerm := s!"{toTerm e t.width x}.val"
    line := fun _ what => lineOf t (toRes e t m.2) what
    inputs := [[]] }

/-- バリアントの値と同じ整数のリテラルを、enumへ変換して返す関数（`body` は、リテラルから返す文を作る） -/
def constIntoFn (kind : String) (e : EnumDecl) (m : String × Int) (body : String → String) : Fn :=
  let name := s!"{kind}_{m.1.toLower}_{e.tag}"
  let x := s!"({(i32 m.2).toNat}#32)"
  { name, e
    source := [s!"{e.ty} {name}() \{ {body (lit m.2)} }"]
    params := [], ret := .enum
    unspecTerm := s!"{ofTerm e true x}.unspec"
    valTerm := s!"{ofTerm e true x}.val"
    line := fun _ what => lineOf .int (roundRes e .int .int m.2) what
    inputs := [[]] }

/-- 整数のリテラルを、`as` でenumへ変換して返す関数 -/
def constFromFn (e : EnumDecl) (m : String × Int) : Fn :=
  constIntoFn "const_from" e m fun v => s!"return {v} as {e.ty};"

/-- 整数のリテラルを、`as` を書かずに、戻り値の型がenumの関数の `return` に書く関数 -/
def constImpFn (e : EnumDecl) (m : String × Int) : Fn :=
  constIntoFn "const_imp" e m fun v => s!"return {v};"

namespace Fn

/-- 関数の定義と、それが使う全ての宣言 -/
def decls (f : Fn) : List String := f.e.source :: f.source

/-- 仮引数の幅 -/
def paramWidth (p : Param) : Nat :=
  match p with
  | .enum => 32
  | .int t => t.width

/-- 引数の値の、Cmのソースでの書き方（enumの値は、その値を持つバリアントの名前） -/
def argSource (f : Fn) (p : Param) (v : Int) : Option String :=
  match p with
  | .enum => ((f.e.members.find? (·.2 == v)).map fun m => f.e.variant m.1)
  | .int _ => some (lit v)

/-- 結果を出力する式（enumの値は `int` へ変換して出力する） -/
def shown (f : Fn) (call : String) : String :=
  match f.ret with
  | .enum => s!"{call} as int"
  | _ => call

/-- 何の結果か（`to_long_level(Level::Low)` の形） -/
def describe (f : Fn) (args : List Int) : String :=
  let shownArgs := (f.params.zip args).map fun (p, v) => (f.argSource p v).getD (toString v)
  s!"{f.name}({", ".intercalate shownArgs})"

/-- 仮引数 `i` に渡す値の並び（重複を除く） -/
def column (inputs : List (List Int)) (i : Nat) : List Int :=
  dedup (inputs.map fun (args : List Int) => (args.drop i).headD 0)

/-- 仮引数ごとの、値の配列の宣言（`a0`、`a1` の順） -/
def arrays (f : Fn) (inputs : List (List Int)) : Option (List String) :=
  f.params.zipIdx.mapM fun ((p, i) : Param × Nat) =>
    let ty := match p with
      | .enum => f.e.ty
      | .int t => t.name
    ((column inputs i).mapM (f.argSource p)).map fun (srcs : List String) =>
      s!"{ty}[{srcs.length}] a{i} = [{", ".intercalate srcs}];"

/--
引数の値の組を渡して、結果を1行ずつ出力する検査。
引数の値は配列に入れ、ループで回す（仮引数が2つなら、2重のループにする）。
`inputs` は、仮引数ごとの値の並びの、全ての組でなければならない。
-/
def execCaseOf (f : Fn) (name : String) (inputs : List (List Int)) : Option ExecCase :=
  let expect := inputs.map fun args => f.line args (f.describe args)
  let print := fun (args : List String) => s!"println(\"\{{f.shown s!"{f.name}({", ".intercalate args})"}}\");"
  match f.params with
  | [] => some { name, decls := f.decls, body := [print []], expect }
  | [_] =>
    (f.arrays inputs).map fun (decls : List String) =>
      { name, decls := f.decls
        body := decls ++ [s!"for (int i = 0; i < {(column inputs 0).length}; i++) \{", "    " ++ print ["a0[i]"], "}"]
        expect }
  | [_, _] =>
    (f.arrays inputs).map fun (decls : List String) =>
      { name, decls := f.decls
        body := decls ++ [
          s!"for (int i = 0; i < {(column inputs 0).length}; i++) \{",
          s!"    for (int j = 0; j < {(column inputs 1).length}; j++) \{",
          "        " ++ print ["a0[i]", "a1[j]"],
          "    }",
          "}" ]
        expect }
  | _ => none

/-- 実行の照合の検査 -/
def execCase (f : Fn) : ExecCase := (f.execCaseOf f.name f.inputs).getD default

/-- 定理の仮引数 -/
def binders (f : Fn) : List (String × String) :=
  f.params.zipIdx.map fun (p, i) => (s!"x{i}", s!"BitVec {paramWidth p}")

/-- 反例の割り当てを、引数の値にする（enumの仮引数の値は、どれかのバリアントの値でなければならない） -/
def counterArgs (f : Fn) (assign : List (String × String)) : Option (List Int) :=
  f.params.zipIdx.mapM fun (p, i) =>
    (counterNat assign s!"x{i}").bind fun n =>
      match p with
      | .enum =>
        let v := (BitVec.ofNat 32 n).toInt
        if f.e.values.contains v then some v else none
      | .int t =>
        let b := BitVec.ofNat t.width n
        some (if t.signed then b.toInt else b.toNat)

/-- 全ての入力についての証明の対象 -/
def proofCase (f : Fn) : ProofCase :=
  -- 引数を変数に入れずに渡す（関数をIRに残すために、1回だけ呼ぶ）
  let sample := f.params.zipIdx.map fun (p, i) =>
    match p with
    | .enum => s!"({f.e.variant (f.e.names.headD "")})"
    | .int _ => s!"({3 + i})"
  { name := f.name
    decls := f.decls
    call := s!"println(\"\{{f.shown s!"{f.name}({", ".intercalate sample})"}}\");"
    binders := f.binders
    irArgs := f.params.zipIdx.map fun (_, i) => s!"x{i}"
    unspec := f.unspecTerm
    val := f.valTerm
    imports := ["CmVerify.Spec.Enum"]
    confirm := fun assign => (f.counterArgs assign).bind fun args => f.execCaseOf f.name [args] }

end Fn

/-- `as` を書かずに変換する先の型（10.3節で、`int` からの変換が診断なしで受理される型） -/
def implicitTypes : List IntTy := [.int, .long]

/-- バリアントの名前を直接書く関数を作るenum（バリアントの数が少ないもの） -/
def constEnum : EnumDecl := levelEnum

/-- 変換だけを行う関数の全て -/
def fns : List Fn :=
  -- `as` でenumから整数へ
  (convEnums.flatMap fun e => IntTy.arith.map (toFn e)) ++
  -- `as` を書かずにenumから `int` と `long` へ
  (convEnums.flatMap fun e => implicitTypes.flatMap fun t => [retFn e t, initFn e t, assignFn e t, argFn e t]) ++
  -- `as` で整数からenumへ
  (convEnums.flatMap fun e => IntTy.arith.map (fromFn e)) ++
  -- `as` を書かずに `int` からenumへ
  (convEnums.flatMap fun e => [impRetFn e, impInitFn e, impAssignFn e, impArgFn e]) ++
  -- 変換して戻す
  (convEnums.flatMap fun e => [roundFn e .int, roundFn e .long, roundFn e .utiny, roundEnumFn e]) ++
  -- 算術と比較の被演算子
  [addFn levelEnum, cmpFn levelEnum .lt, cmpFn levelEnum .eq, cmpFn edgeEnum .ge, cmpIntFn levelEnum .eq, cmpIntFn levelEnum .gt] ++
  -- バリアントの名前と、整数のリテラル
  (constEnum.members.flatMap fun m => IntTy.arith.map (constFn constEnum m)) ++
  (constEnum.members.flatMap fun m => implicitTypes.map (constRetFn constEnum m)) ++
  (constEnum.members.flatMap fun m => [constFromFn constEnum m, constImpFn constEnum m])

/-- 証明の対象 -/
def proofs : List ProofCase := fns.map (·.proofCase)

/-- 関数を、値の配列とループで呼ぶ検査 -/
def fnCases : List ExecCase := fns.map (·.execCase)

-- 関数の名前は重ならない
#guard (dedup (fns.map (·.name))).length == fns.length
-- どの関数にも、渡す値の組があり、検査を作れる
#guard fns.all fun f => !f.inputs.isEmpty && (f.execCaseOf f.name f.inputs).isSome
-- 期待する行の数は、渡す値の組の数と同じである
#guard fns.all fun f => f.execCase.expect.length == f.inputs.length
-- 実行の照合で渡す値の組には、値を規定しない行が無い（あふれる足し算を除く）
#guard fns.all fun f => f.execCase.expect.all (!·.isUnspec)
-- 渡す値の組は、仮引数ごとの値の並びの、全ての組である（ループで回す順と同じ）
#guard fns.all fun f =>
  match f.params with
  | [_, _] => f.inputs == (Fn.column f.inputs 0).flatMap fun a => (Fn.column f.inputs 1).map fun b => [a, b]
  | [_] => f.inputs == (Fn.column f.inputs 0).map fun a => [a]
  | _ => f.inputs == [[]]
-- 関数の定義
#guard (toFn levelEnum .long).source == ["long to_long_level(Level d) { return d as long; }"]
#guard (fromFn levelEnum .utiny).source == ["Level from_utiny_level(utiny n) { return n as Level; }"]
#guard (impAssignFn levelEnum).source == ["Level imp_assign_level(int n) { Level d = Level::Low; d = n; return d; }"]
#guard (constFromFn levelEnum ("Low", -5)).source == ["Level const_from_low_level() { return (-5) as Level; }"]
#guard (constFn levelEnum ("Low", -5) .utiny).source == ["utiny const_low_utiny_level() { return Level::Low as utiny; }"]
-- 検査の本体
#guard (toFn levelEnum .long).execCase.body == [
  "Level[3] a0 = [Level::Low, Level::Mid, Level::High];",
  "for (int i = 0; i < 3; i++) {",
  "    println(\"{to_long_level(a0[i])}\");",
  "}" ]
#guard (fromFn levelEnum .utiny).execCase.body == [
  "utiny[1] a0 = [100];",
  "for (int i = 0; i < 1; i++) {",
  "    println(\"{from_utiny_level(a0[i]) as int}\");",
  "}" ]
-- 期待する行
#guard (toFn levelEnum .utiny).execCase.expect.map (·.text) == ["251", "252", "100"]
#guard (toFn levelEnum .long).execCase.expect.map (·.text) == ["-5", "-4", "100"]
#guard (fromFn edgeEnum .utiny).execCase.expect.map (·.text) == ["0", "1", "255"]
#guard (cmpFn levelEnum .lt).execCase.expect.map (·.text) ==
  ["false", "true", "true", "false", "false", "true", "false", "false", "false"]
#guard ((addFn levelEnum).execCase.expect.map (·.text)).take 5 == ["-5", "-4", "-6", "995", "-1005"]
-- 定理に書く式
#guard (toFn levelEnum .long).valTerm == "(Spec.Enum.toInt [4294967291#32, 4294967292#32, 100#32] 64 x0).val"
#guard (fromFn levelEnum .utiny).unspecTerm == "(Spec.Enum.ofInt [4294967291#32, 4294967292#32, 100#32] false x0).unspec"
-- 反例の値は、enumの仮引数ではバリアントの値として読む
#guard (toFn levelEnum .long).counterArgs [("x0", "4294967292#32")] == some [-4]
#guard (toFn levelEnum .long).counterArgs [("x0", "7#32")] == none
#guard (fromFn levelEnum .tiny).counterArgs [("x0", "251#8")] == some [-5]
#guard (fromFn levelEnum .utiny).counterArgs [("x0", "251#8")] == some [251]

end CmVerify.Items.Cm.Conv05
