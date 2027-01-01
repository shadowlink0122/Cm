import CmVerify.Items.Cm.Conv05.Paths
import CmVerify.Spec.Compound
import CmVerify.Spec.Mixed

/-!
# CM-CONV-05 の、演算子の被演算子と配列の添字に書くenumの値

`docs/design/CANONICAL_SPEC.md` の10.16節は、値enumを「`int`と互換」と定めている。
enumの値を、演算子の被演算子と、配列の添字に書いた結果が、`int` へ変換した値で計算した結果になることを確かめる。
演算そのものの期待値は、`CmVerify/Spec/Int.lean` の定義で求める（演算の網羅は `CM-OP` の項目が扱うので、ここでは、あふれない値と、`0` でない除数だけを使う）。

二項演算（`+`、`-`、`*`、`/`、`%`、`&`、`|`、`^`、`<<`、`>>`）ごとに、次の検査を作る。

- `operand_<演算>_level`: バリアントの名前を左に、`int` のリテラルを右に書く
- `operand_<演算>_rev_level`: `int` のリテラルを左に、バリアントの名前を右に書く（シフトを除く）
- `operand_global_<演算>_level`: 同じ式を、グローバルの `const` の初期化子に書く
- `operand_var_<演算>_level`: 配列から読んだenumの値を左に、配列から読んだ `int` の値を右に書く
- `operand_var_<演算>_rev_level`: 配列から読んだ `int` の値を左に、配列から読んだenumの値を右に書く（シフトを除く）

比較（`==`、`!=`、`<`、`<=`、`>`、`>=`）ごとに、次の検査を作る。

- `operand_<比較>_level`: バリアントの名前どうしを比べる
- `operand_global_<比較>_level`: 同じ式を、グローバルの `const` の初期化子に書く
- `operand_<比較>_int_level`: バリアントの名前と、`int` のリテラルを比べる
- `operand_var_<比較>_level`: enumの変数と、バリアントの名前を比べる
- `operand_int_<比較>_level`: `int` の変数と、バリアントの名前を比べる
- `operand_int_<比較>_rev_level`: バリアントの名前と、`int` の変数を比べる
- `operand_long_<比較>_level`: `long` の変数と、バリアントの名前を比べる（`int` の値を `long` へ広げて比べる。10.2節）

そのほかに、次の検査を作る。

- `operand_lt_edge`: `int` の範囲の両端の値を持つバリアントの名前どうしの `<`
- `operand_sum_level`: バリアントの名前どうしの `+`
- `operand_neg_level`、`operand_not_level`、`operand_var_neg_level`、`operand_var_not_level`: 単項の `-` と `~`
- `operand_compound_<演算>_level`: `int` の変数への `+=`、`-=`、`*=` の右辺
- `index_name_<enum>`、`index_param_<enum>`、`index_store_<enum>`: 配列の添字（値が小さく、負でないenumだけ）
-/

namespace CmVerify.Items.Cm.Conv05

open CmVerify.Gen
open CmVerify.Spec

/-- `int` の値の行 -/
def intLine (r : Res (BitVec 32)) (what : String) : Line := lineOf .int r what

/-- `int` の値のビット列 -/
def int32 (v : Int) : BitVec 32 := BitVec.ofInt 32 v

/-- 被演算子の検査に使うenum（負の値と、正の値の両方を持つ） -/
def operandEnum : EnumDecl := levelEnum

/-- 二項演算と、相手にする `int` の値（あふれず、除数が `0` にならず、シフト量が負にならない値） -/
def binaryOps : List (BinOp × List Int) := [
  (.add, [0, 1, -1, 1000]),
  (.sub, [0, 1, -1, 1000]),
  (.mul, [0, 1, -1, 3]),
  (.div, [1, -1, 3, -7]),
  (.mod, [1, -1, 3, -7]),
  (.band, [0, 1, -1, 255]),
  (.bor, [0, 1, -1, 255]),
  (.bxor, [0, 1, -1, 255]),
  (.shl, [0, 1, 4]),
  (.shr, [0, 1, 4]) ]

/-- enumの値を右に書く検査を作る二項演算（負のシフト量になるシフトを除く） -/
def reversible (op : BinOp) : Bool :=
  match op with
  | .shl | .shr => false
  | _ => true

/-- enumの値（値が `v` のバリアント）を左、`int` の `n` を右にした二項演算の結果 -/
def leftRes (e : EnumDecl) (op : BinOp) (v n : Int) : Res (BitVec 32) :=
  let a := asInt e v
  after a (Spec.Int.binop op true a.val (int32 n))

/-- `int` の `n` を左、enumの値（値が `v` のバリアント）を右にした二項演算の結果 -/
def rightRes (e : EnumDecl) (op : BinOp) (n v : Int) : Res (BitVec 32) :=
  let b := asInt e v
  after b (Spec.Int.binop op true (int32 n) b.val)

/-- 式の値を `int` のローカル変数に入れて出力する文（変数の名前は `r<番号>`） -/
def intStmts (k : Nat) (expr : String) : List String := [s!"int r{k} = {expr};", printOf s!"r{k}"]

/-- 式の値を `bool` のローカル変数に入れて出力する文（変数の名前は `b<番号>`） -/
def boolStmts (k : Nat) (expr : String) : List String := [s!"bool b{k} = {expr};", printOf s!"b{k}"]

/-- バリアントの名前を左に、`int` のリテラルを右に書く -/
def binaryNameCase (e : EnumDecl) (op : BinOp) (ns : List Int) : ExecCase :=
  let pairs := e.members.flatMap fun m => ns.map fun n => (m, n)
  { name := s!"operand_{op.name}_{e.tag}"
    decls := [e.source]
    body := pairs.zipIdx.flatMap fun ((m, n), k) => intStmts k s!"{e.variant m.1} {op.symbol} {lit n}"
    expect := pairs.map fun (m, n) => intLine (leftRes e op m.2 n) s!"{e.variant m.1} {op.symbol} {n}" }

/-- `int` のリテラルを左に、バリアントの名前を右に書く -/
def binaryNameRevCase (e : EnumDecl) (op : BinOp) (ns : List Int) : ExecCase :=
  let pairs := e.members.flatMap fun m => ns.map fun n => (m, n)
  { name := s!"operand_{op.name}_rev_{e.tag}"
    decls := [e.source]
    body := pairs.zipIdx.flatMap fun ((m, n), k) => intStmts k s!"{lit n} {op.symbol} {e.variant m.1}"
    expect := pairs.map fun (m, n) => intLine (rightRes e op n m.2) s!"{n} {op.symbol} {e.variant m.1}" }

/-- グローバルの `const` の初期化子で、バリアントの名前を左に、`int` のリテラルを右に書く -/
def binaryGlobalCase (e : EnumDecl) (op : BinOp) (ns : List Int) : ExecCase :=
  let pairs := e.members.flatMap fun m => ns.map fun n => (m, n)
  let name := fun (k : Nat) => s!"OG_{op.name}_{e.tag}_{k}"
  { name := s!"operand_global_{op.name}_{e.tag}"
    decls := e.source :: pairs.zipIdx.map fun ((m, n), k) =>
      s!"const int {name k} = {e.variant m.1} {op.symbol} {lit n};"
    body := pairs.zipIdx.map fun (_, k) => printOf (name k)
    expect := pairs.map fun (m, n) =>
      intLine (leftRes e op m.2 n) s!"グローバルの const の初期化子に書いた {e.variant m.1} {op.symbol} {n}" }

/-- enumの配列と `int` の配列を、2重のループで回す本体（`stmts` は、`xs[i]` と `ns[j]` を使う文の並び） -/
def gridBody (e : EnumDecl) (ns : List Int) (stmts : List String) : List String :=
  [ s!"{e.ty}[{e.size}] xs = {e.arrayLiteral};",
    s!"int[{ns.length}] ns = [{", ".intercalate (ns.map lit)}];",
    s!"for (int i = 0; i < {e.size}; i++) \{",
    s!"    for (int j = 0; j < {ns.length}; j++) \{" ] ++
  stmts.map (s!"        {·}") ++
  [ "    }",
    "}" ]

/-- 配列から読んだenumの値を左に、配列から読んだ `int` の値を右に書く -/
def binaryVarCase (e : EnumDecl) (op : BinOp) (ns : List Int) : ExecCase :=
  { name := s!"operand_var_{op.name}_{e.tag}"
    decls := [e.source]
    body := gridBody e ns [s!"int r = xs[i] {op.symbol} ns[j];", printOf "r"]
    expect := e.members.flatMap fun m => ns.map fun n =>
      intLine (leftRes e op m.2 n) s!"{e.variant m.1} を入れた要素 {op.symbol} {n}" }

/-- 配列から読んだ `int` の値を左に、配列から読んだenumの値を右に書く -/
def binaryVarRevCase (e : EnumDecl) (op : BinOp) (ns : List Int) : ExecCase :=
  { name := s!"operand_var_{op.name}_rev_{e.tag}"
    decls := [e.source]
    body := gridBody e ns [s!"int r = ns[j] {op.symbol} xs[i];", printOf "r"]
    expect := e.members.flatMap fun m => ns.map fun n =>
      intLine (rightRes e op n m.2) s!"{n} {op.symbol} {e.variant m.1} を入れた要素" }

/-- 二項演算の検査 -/
def binaryCases (e : EnumDecl) : List ExecCase :=
  binaryOps.flatMap fun (op, ns) =>
    [binaryNameCase e op ns, binaryVarCase e op ns] ++
    (if reversible op then [binaryNameRevCase e op ns, binaryVarRevCase e op ns] else [])

/-- 比較の全て -/
def cmpOps : List CmpOp := [.eq, .ne, .lt, .le, .gt, .ge]

/-- enumの値どうしの比較の結果（`int` の値として比べる） -/
def cmpLine (e : EnumDecl) (op : CmpOp) (v w : Int) (what : String) : Line :=
  let a := asInt e v
  let b := asInt e w
  boolLine (a.unspec || b.unspec) (Spec.Int.cmp op true a.val b.val) what

/-- enumの値と `int` の値の比較の結果 -/
def cmpIntLine (e : EnumDecl) (op : CmpOp) (v n : Int) (what : String) : Line :=
  let a := asInt e v
  boolLine a.unspec (Spec.Int.cmp op true a.val (int32 n)) what

/-- `int` の値とenumの値の比較の結果（`int` の値が左） -/
def intCmpLine (e : EnumDecl) (op : CmpOp) (n v : Int) (what : String) : Line :=
  let b := asInt e v
  boolLine b.unspec (Spec.Int.cmp op true (int32 n) b.val) what

/-- バリアントの値と、その前後の `int` の値 -/
def neighbors (e : EnumDecl) : List Int :=
  (dedup (e.values.flatMap fun v => [v - 1, v, v + 1])).filter (inType .int)

/-- バリアントの名前どうしを比べる -/
def cmpNameCase (e : EnumDecl) (op : CmpOp) : ExecCase :=
  let pairs := e.members.flatMap fun m => e.members.map fun k => (m, k)
  { name := s!"operand_{op.name}_{e.tag}"
    decls := [e.source]
    body := pairs.zipIdx.flatMap fun ((m, k), i) => boolStmts i s!"{e.variant m.1} {op.symbol} {e.variant k.1}"
    expect := pairs.map fun (m, k) => cmpLine e op m.2 k.2 s!"{e.variant m.1} {op.symbol} {e.variant k.1}" }

/-- グローバルの `const` の初期化子で、バリアントの名前どうしを比べる -/
def cmpGlobalCase (e : EnumDecl) (op : CmpOp) : ExecCase :=
  let pairs := e.members.flatMap fun m => e.members.map fun k => (m, k)
  let name := fun (i : Nat) => s!"OB_{op.name}_{e.tag}_{i}"
  { name := s!"operand_global_{op.name}_{e.tag}"
    decls := e.source :: pairs.zipIdx.map fun ((m, k), i) =>
      s!"const bool {name i} = {e.variant m.1} {op.symbol} {e.variant k.1};"
    body := pairs.zipIdx.map fun (_, i) => printOf (name i)
    expect := pairs.map fun (m, k) =>
      cmpLine e op m.2 k.2 s!"グローバルの const の初期化子に書いた {e.variant m.1} {op.symbol} {e.variant k.1}" }

/-- バリアントの名前と、`int` のリテラルを比べる -/
def cmpNameIntCase (e : EnumDecl) (op : CmpOp) : ExecCase :=
  let pairs := e.members.flatMap fun m => (neighbors e).map fun n => (m, n)
  { name := s!"operand_{op.name}_int_{e.tag}"
    decls := [e.source]
    body := pairs.zipIdx.flatMap fun ((m, n), i) => boolStmts i s!"{e.variant m.1} {op.symbol} {lit n}"
    expect := pairs.map fun (m, n) => cmpIntLine e op m.2 n s!"{e.variant m.1} {op.symbol} {n}" }

/-- enumの変数と、バリアントの名前を比べる -/
def cmpVarCase (e : EnumDecl) (op : CmpOp) : ExecCase :=
  { name := s!"operand_var_{op.name}_{e.tag}"
    decls := [e.source]
    body := [
      s!"{e.ty}[{e.size}] xs = {e.arrayLiteral};",
      s!"for (int i = 0; i < {e.size}; i++) \{",
      s!"    {e.ty} d = xs[i];" ] ++
      (e.names.zipIdx.flatMap fun (n, k) => (boolStmts k s!"d {op.symbol} {e.variant n}").map (s!"    {·}")) ++
      ["}"]
    expect := e.members.flatMap fun m => e.members.map fun k =>
      cmpLine e op m.2 k.2 s!"{e.variant m.1} を入れた変数 {op.symbol} {e.variant k.1}" }

/-- `int` の変数と、バリアントの名前を比べる（`rev` が真なら、バリアントの名前を左に書く） -/
def cmpIntVarCase (e : EnumDecl) (op : CmpOp) (rev : Bool) : ExecCase :=
  let ns := neighbors e
  { name := if rev then s!"operand_int_{op.name}_rev_{e.tag}" else s!"operand_int_{op.name}_{e.tag}"
    decls := [e.source]
    body := [
      s!"int[{ns.length}] ns = [{", ".intercalate (ns.map lit)}];",
      s!"for (int i = 0; i < {ns.length}; i++) \{",
      "    int n = ns[i];" ] ++
      (e.names.zipIdx.flatMap fun (v, k) =>
        (boolStmts k (if rev then s!"{e.variant v} {op.symbol} n" else s!"n {op.symbol} {e.variant v}")).map (s!"    {·}")) ++
      ["}"]
    expect := ns.flatMap fun n => e.members.map fun m =>
      if rev then cmpIntLine e op m.2 n s!"{e.variant m.1} {op.symbol} {n} を入れた int の変数"
      else intCmpLine e op n m.2 s!"{n} を入れた int の変数 {op.symbol} {e.variant m.1}" }

/-- `long` の変数に入れる値（バリアントの値と、下位32ビットがバリアントの値と同じで `int` に収まらない値） -/
def longOperands (e : EnumDecl) : List Int :=
  dedup (e.values ++ e.values.map (· + 4294967296) ++ e.values.map (· - 4294967296))

/-- `long` の変数と、バリアントの名前を比べる -/
def cmpLongVarCase (e : EnumDecl) (op : CmpOp) : ExecCase :=
  let ws := longOperands e
  { name := s!"operand_long_{op.name}_{e.tag}"
    decls := [e.source]
    body := [
      s!"long[{ws.length}] ws = [{", ".intercalate (ws.map lit)}];",
      s!"for (int i = 0; i < {ws.length}; i++) \{",
      "    long w = ws[i];" ] ++
      (e.names.zipIdx.flatMap fun (v, k) => (boolStmts k s!"w {op.symbol} {e.variant v}").map (s!"    {·}")) ++
      ["}"]
    expect := ws.flatMap fun w => e.members.map fun m =>
      let b := asInt e m.2
      -- 左右とも符号付きなので、`long` の幅へ広げて、符号付きで比べる
      let r := Spec.Mixed.intCmp op true true .signed 64 (BitVec.ofInt 64 w) b.val
      boolLine (b.unspec || r.unspec) r.val s!"{w} を入れた long の変数 {op.symbol} {e.variant m.1}" }

/-- 比較の検査 -/
def cmpCases (e : EnumDecl) : List ExecCase :=
  cmpOps.flatMap fun op =>
    [cmpNameCase e op, cmpNameIntCase e op, cmpVarCase e op, cmpIntVarCase e op false, cmpIntVarCase e op true,
      cmpLongVarCase e op]

/-- バリアントの名前どうしの `+` -/
def operandSumCase (e : EnumDecl) : ExecCase :=
  let pairs := e.members.flatMap fun m => e.members.map fun k => (m, k)
  { name := s!"operand_sum_{e.tag}"
    decls := [e.source]
    body := pairs.zipIdx.flatMap fun ((m, k), i) => intStmts i s!"{e.variant m.1} + {e.variant k.1}"
    expect := pairs.map fun (m, k) =>
      let a := asInt e m.2
      let b := asInt e k.2
      intLine (after a (after b (Spec.Int.binop .add true a.val b.val))) s!"{e.variant m.1} + {e.variant k.1}" }

/-- 単項演算の全て -/
def unaryOps : List UnOp := [.neg, .bnot]

/-- 単項演算の結果 -/
def unaryLine (e : EnumDecl) (op : UnOp) (m : String × Int) (what : String) : Line :=
  let a := asInt e m.2
  intLine { panic := a.panic, unspec := a.unspec, val := Spec.Int.unop op a.val } what

/-- バリアントの名前に、単項演算を書く -/
def unaryNameCase (e : EnumDecl) (op : UnOp) : ExecCase :=
  { name := s!"operand_{op.name}_{e.tag}"
    decls := [e.source]
    body := e.names.zipIdx.flatMap fun (n, k) => intStmts k s!"{op.symbol}{e.variant n}"
    expect := e.members.map fun m => unaryLine e op m s!"{op.symbol}{e.variant m.1}" }

/-- enumの変数に、単項演算を書く -/
def unaryVarCase (e : EnumDecl) (op : UnOp) : ExecCase :=
  { name := s!"operand_var_{op.name}_{e.tag}"
    decls := [e.source]
    body := [
      s!"{e.ty}[{e.size}] xs = {e.arrayLiteral};",
      s!"for (int i = 0; i < {e.size}; i++) \{",
      s!"    {e.ty} d = xs[i];",
      s!"    int r = {op.symbol}d;",
      "    " ++ printOf "r",
      "}" ]
    expect := e.members.map fun m => unaryLine e op m s!"{op.symbol}（{e.variant m.1} を入れた変数）" }

/-- 複合代入の右辺にバリアントの名前を書く演算 -/
def compoundOps : List BinOp := [.add, .sub, .mul]

/-- `int` の変数への複合代入の右辺に、バリアントの名前を書く（左辺に入る値は `CmVerify/Spec/Compound.lean` の定義で求める） -/
def compoundCase (e : EnumDecl) (op : BinOp) : ExecCase :=
  let start : Int := 1000
  { name := s!"operand_compound_{op.name}_{e.tag}"
    decls := [e.source]
    body := perVariant e fun v i => [s!"int acc{i} = {start};", s!"acc{i} {op.symbol}= {v};", printOf s!"acc{i}"]
    expect := e.members.map fun m =>
      let b := asInt e m.2
      intLine (after b (Spec.Compound.intAssign op true true 32 (int32 start) b.val))
        s!"{start} に {e.variant m.1} を {op.symbol}= する" }

/-- 添字に使うenum（値が小さく、負でないもの） -/
def indexEnums : List EnumDecl := [plainEnum, directionEnum]

/-- 添字で読む配列の長さ -/
def tableSize : Nat := 12

/-- 添字 `i` の要素の値 -/
def tableValue (i : Nat) : Int := 100 + i

/-- 配列の宣言 -/
def tableDecl : String :=
  s!"int[{tableSize}] table = [{", ".intercalate ((List.range tableSize).map fun i => toString (tableValue i))}];"

/-- enumの値（値が `v` のバリアント）を添字にして読んだ要素の行 -/
def indexLine (e : EnumDecl) (m : String × Int) : Line :=
  let a := asInt e m.2
  -- 添字は `int` としての値である（範囲の外なら、結果を規定しない）
  if a.unspec || a.val.toInt < 0 || a.val.toInt ≥ tableSize then unspecLine .int s!"table[{e.variant m.1}]"
  else Line.exact (toString (tableValue a.val.toInt.toNat)) s!"table[{e.variant m.1}]"

/-- バリアントの名前を添字に書いて読む -/
def indexNameCase (e : EnumDecl) : ExecCase :=
  { name := s!"index_name_{e.tag}"
    decls := [e.source]
    body := tableDecl :: perVariant e fun v _ => [printOf s!"table[{v}]"]
    expect := e.members.map (indexLine e) }

/-- 仮引数で受けたenumの値を添字に書いて読む -/
def indexParamCase (e : EnumDecl) : ExecCase :=
  { name := s!"index_param_{e.tag}"
    decls := [e.source, s!"int at_{e.tag}({e.ty} d) \{ {tableDecl} return table[d]; }"]
    body := [
      s!"{e.ty}[{e.size}] xs = {e.arrayLiteral};",
      s!"for (int i = 0; i < {e.size}; i++) \{",
      "    " ++ printOf s!"at_{e.tag}(xs[i])",
      "}" ]
    expect := e.members.map (indexLine e) }

/-- バリアントの名前を添字に書いて書き込み、配列の全ての要素を読む -/
def indexStoreCase (e : EnumDecl) : ExecCase :=
  let stored := fun (i : Nat) => (500 : Int) + i
  let final : List Int := (List.range tableSize).map fun (i : Nat) =>
    match e.values.zipIdx.find? (·.1 == Int.ofNat i) with
    | some (_, k) => stored k
    | none => tableValue i
  { name := s!"index_store_{e.tag}"
    decls := [e.source]
    body := [tableDecl] ++ (perVariant e fun v i => [s!"table[{v}] = {stored i};"]) ++ [
      s!"for (int i = 0; i < {tableSize}; i++) \{",
      "    " ++ printOf "table[i]",
      "}" ]
    expect := final.zipIdx.map fun (v, i) => Line.exact (toString v) s!"書き込みの後の table[{i}]" }

/-- バリアントの名前とリテラルだけを書く検査（コンパイル時に計算できる式） -/
def operandConstCases : List ExecCase :=
  (binaryOps.flatMap fun (op, ns) =>
    [binaryNameCase operandEnum op ns, binaryGlobalCase operandEnum op ns] ++
    (if reversible op then [binaryNameRevCase operandEnum op ns] else [])) ++
  (cmpOps.flatMap fun op => [cmpNameCase operandEnum op, cmpGlobalCase operandEnum op, cmpNameIntCase operandEnum op]) ++
  [cmpNameCase edgeEnum .lt, operandSumCase operandEnum] ++
  unaryOps.map (unaryNameCase operandEnum) ++
  compoundOps.map (compoundCase operandEnum)

/-- 実行時の値を被演算子と添字に書く検査 -/
def operandRuntimeCases : List ExecCase :=
  (binaryOps.flatMap fun (op, ns) =>
    binaryVarCase operandEnum op ns :: (if reversible op then [binaryVarRevCase operandEnum op ns] else [])) ++
  (cmpOps.flatMap fun op =>
    [cmpVarCase operandEnum op, cmpIntVarCase operandEnum op false, cmpIntVarCase operandEnum op true,
      cmpLongVarCase operandEnum op]) ++
  unaryOps.map (unaryVarCase operandEnum) ++
  indexEnums.flatMap fun e => [indexNameCase e, indexParamCase e, indexStoreCase e]

/-- 被演算子と添字の検査の全て -/
def operandCases : List ExecCase := operandConstCases ++ operandRuntimeCases

-- 検査の名前は重ならない
#guard (dedup (operandCases.map (·.name))).length == operandCases.length
-- 被演算子の検査には、値を規定しない行が無い（あふれる演算と、`0` での除算と、負のシフト量を書いていない）
#guard operandCases.all fun c => !c.expect.isEmpty && c.expect.all (!·.isUnspec)
#guard binaryOps.all fun (op, ns) => operandEnum.values.all fun v => ns.all fun n =>
  !(leftRes operandEnum op v n).panic && (!reversible op || !(rightRes operandEnum op n v).panic)
-- 同じまとまりに並ぶグローバルの `const` の名前は重ならない
#guard
  let consts := (dedup (operandConstCases.flatMap (·.decls))).filter (·.startsWith "const ")
  let names := consts.map fun d => (((d.splitOn " = ").headD "").splitOn " ").getLastD ""
  !names.isEmpty && (dedup names).length == names.length
-- 期待する行の数は、出力する文の数と同じである
#guard operandCases.all fun c =>
  c.name.startsWith "index_" || c.name.startsWith "operand_var_" || c.name.startsWith "operand_int_" ||
  c.name.startsWith "operand_long_" || c.expect.length == (c.body.filter (·.startsWith "println")).length
-- 検査の本体
#guard (binaryNameCase levelEnum .sub [1, -1]).body.take 4 == [
  "int r0 = Level::Low - 1;", "println(\"{r0}\");",
  "int r1 = Level::Low - (-1);", "println(\"{r1}\");" ]
#guard (binaryNameRevCase levelEnum .div [3]).body.take 2 == ["int r0 = 3 / Level::Low;", "println(\"{r0}\");"]
#guard (binaryVarCase levelEnum .shl [0, 1, 4]).body == [
  "Level[3] xs = [Level::Low, Level::Mid, Level::High];",
  "int[3] ns = [0, 1, 4];",
  "for (int i = 0; i < 3; i++) {",
  "    for (int j = 0; j < 3; j++) {",
  "        int r = xs[i] << ns[j];",
  "        println(\"{r}\");",
  "    }",
  "}" ]
#guard (cmpVarCase levelEnum .eq).body == [
  "Level[3] xs = [Level::Low, Level::Mid, Level::High];",
  "for (int i = 0; i < 3; i++) {",
  "    Level d = xs[i];",
  "    bool b0 = d == Level::Low;", "    println(\"{b0}\");",
  "    bool b1 = d == Level::Mid;", "    println(\"{b1}\");",
  "    bool b2 = d == Level::High;", "    println(\"{b2}\");",
  "}" ]
#guard (cmpIntVarCase levelEnum .ne true).body.take 5 == [
  "int[7] ns = [(-6), (-5), (-4), (-3), 99, 100, 101];",
  "for (int i = 0; i < 7; i++) {",
  "    int n = ns[i];",
  "    bool b0 = Level::Low != n;", "    println(\"{b0}\");" ]
#guard (unaryNameCase levelEnum .neg).body.take 2 == ["int r0 = -Level::Low;", "println(\"{r0}\");"]
#guard (binaryGlobalCase levelEnum .shr [1]).decls == [
  "enum Level { Low = -5, Mid, High = 100 }",
  "const int OG_shr_level_0 = Level::Low >> 1;",
  "const int OG_shr_level_1 = Level::Mid >> 1;",
  "const int OG_shr_level_2 = Level::High >> 1;" ]
#guard (binaryGlobalCase levelEnum .shr [1]).body.take 1 == ["println(\"{OG_shr_level_0}\");"]
#guard (cmpGlobalCase levelEnum .lt).decls.take 3 == [
  "enum Level { Low = -5, Mid, High = 100 }",
  "const bool OB_lt_level_0 = Level::Low < Level::Low;",
  "const bool OB_lt_level_1 = Level::Low < Level::Mid;" ]
#guard (compoundCase levelEnum .mul).body.take 3 == ["int acc0 = 1000;", "acc0 *= Level::Low;", "println(\"{acc0}\");"]
-- 期待する行（規則から手で求めた値）
#guard (binaryNameCase levelEnum .add [0, 1, -1, 1000]).expect.map (·.text) ==
  ["-5", "-4", "-6", "995", "-4", "-3", "-5", "996", "100", "101", "99", "1100"]
#guard (binaryNameCase levelEnum .div [1, -1, 3, -7]).expect.map (·.text) ==
  ["-5", "5", "-1", "0", "-4", "4", "-1", "0", "100", "-100", "33", "-14"]
#guard (binaryNameRevCase levelEnum .mod [1, -1, 3, -7]).expect.map (·.text) ==
  ["1", "-1", "3", "-2", "1", "-1", "3", "-3", "1", "-1", "3", "-7"]
#guard (binaryNameCase levelEnum .shr [0, 1, 4]).expect.map (·.text) == ["-5", "-3", "-1", "-4", "-2", "-1", "100", "50", "6"]
#guard (binaryNameCase levelEnum .bor [255]).expect.map (·.text) == ["-1", "-1", "255"]
#guard (operandSumCase levelEnum).expect.map (·.text) == ["-10", "-9", "95", "-9", "-8", "96", "95", "96", "200"]
#guard (cmpNameCase levelEnum .lt).expect.map (·.text) ==
  ["false", "true", "true", "false", "false", "true", "false", "false", "false"]
-- グローバルの `const` の初期化子に書いた式の期待値は、関数の中に書いた同じ式と同じである
#guard binaryOps.all fun (op, ns) =>
  (binaryGlobalCase levelEnum op ns).expect.map (·.text) == (binaryNameCase levelEnum op ns).expect.map (·.text)
#guard cmpOps.all fun op =>
  (cmpGlobalCase levelEnum op).expect.map (·.text) == (cmpNameCase levelEnum op).expect.map (·.text)
#guard (cmpIntVarCase levelEnum .eq false).expect.map (·.text) == [
  "false", "false", "false", "true", "false", "false", "false", "true", "false", "false", "false", "false",
  "false", "false", "false", "false", "false", "true", "false", "false", "false" ]
#guard (unaryNameCase levelEnum .neg).expect.map (·.text) == ["5", "4", "-100"]
#guard (unaryNameCase levelEnum .bnot).expect.map (·.text) == ["4", "3", "-101"]
#guard (compoundCase levelEnum .sub).expect.map (·.text) == ["1005", "1004", "900"]
-- `long` の変数との比較は、下位32ビットだけが同じ値を、等しいとしない
#guard longOperands levelEnum ==
  [-5, -4, 100, 4294967291, 4294967292, 4294967396, -4294967301, -4294967300, -4294967196]
#guard ((cmpLongVarCase levelEnum .eq).expect.map (·.text)).take 12 == [
  "true", "false", "false", "false", "true", "false", "false", "false", "true",
  "false", "false", "false" ]
#guard ((cmpLongVarCase levelEnum .eq).expect.drop 9).all (·.text == "false")
-- 添字
#guard (indexNameCase directionEnum).expect.map (·.text) == ["100", "101", "110", "111"]
#guard (indexStoreCase directionEnum).expect.map (·.text) ==
  ["500", "501", "102", "103", "104", "105", "106", "107", "108", "109", "502", "503"]
#guard indexEnums.all fun e => e.values.all fun v => 0 ≤ v && v < tableSize

end CmVerify.Items.Cm.Conv05
