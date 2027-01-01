import CmVerify.Item
import CmVerify.Items.Nat.RtReg01.Forms
import CmVerify.Items.Nat.RtReg01.Link

/-!
# NAT-RT-REG-01: ランタイムの関数の表

コンパイラが呼び出しを生成しうるランタイムの関数の表（`src/internal/codegen/common/builtin_registry.hpp` の `kBuiltinSigs`）の、全ての関数に、nativeでの定義があることを確かめる。
検証項目の説明は `docs/design/v0.18.0/lean-items/nat-rt-reg-01.md` にある。

方法は、道具を使う検査だけである。

- 表の1行ごとの検査: `cm` のリンクで、シンボルが見つかる（`Link.lean`）
- `table_rows`、`table_order`: 表を読み落としていないことと、名前の昇順に並ぶこと（`Table.lean`）
- `calls_<書き方>`: 定義の無い関数に当たるCmの書き方が、リンクできて、期待した値になる（`Forms.lean`）
-/

namespace CmVerify.Items.Nat.RtReg01

open CmVerify.Backend CmVerify.Backend.Native CmVerify.Report

/-- 表のファイル（`lean/` からの相対パス） -/
def tablePath : System.FilePath := ".." / "src" / "internal" / "codegen" / "common" / "builtin_registry.hpp"

def itemId : String := "NAT-RT-REG-01"

/-- 結果の1行（`fault` が無ければ成功） -/
def row (opt : Nat) (name : String) (fault : Option String) (proof : String) : Row :=
  { item := itemId, case := name, opt, method := .tool, outcome := if fault.isSome then .fail else .pass, detail := fault.getD proof }

/-- 表の形の検査（読んだ行の数と、並びの順） -/
def tableFaults (text : String) (entries : List Entry) : List (String × Option String × String) :=
  let n := countRows text
  let bad := disorder entries
  [("table_rows", if entries.length == n && n > 0 then none else some s!"読んだ行は {entries.length} 個で、別の方法で数えた行は {n} 個である", s!"{n} 行を読んだ"),
   ("table_order", if bad.isEmpty then none else some s!"名前の昇順に並んでいない（二分探索で見つからない行ができる）: {", ".intercalate (bad.map fun (a, b) => s!"{a} の次に {b}")}", "名前は昇順で、重なりが無い")]

/-- 書き方のプログラムの、MIRとLLVM IRに現れた名前 -/
structure Used where
  mir : List String := []
  ir : List String := []
  deriving Inhabited

/--
1つの関数の検査（誤りの理由か、根拠を返す）。

定義の無い関数は、次のように分ける。

- LLVM IRに呼び出しが現れる: 利用者のプログラムがリンクできなくなるので、誤りである
- MIRにだけ現れる: コード生成が、他の関数の呼び出しに展開する名前なので、定義は要らない
- どちらにも現れない: 使われない行が表に残っているので、誤りである
-/
def judge (linked : Linked) (used : Used) (e : Entry) : Except String String :=
  if linked.missing.contains e.symbol then
    if used.ir.contains e.symbol then .error s!"`{e.symbol}` の呼び出しが生成されるが、nativeでリンクするランタイムにもCライブラリにも定義が無い"
    else if used.mir.contains e.name then .ok "MIRの中だけで使う名前で、LLVM IRでは他の関数の呼び出しに展開される（定義は要らない）"
    else .error "表にあるだけで、ランタイムにもCライブラリにも定義が無く、対応する書き方のMIRにもLLVM IRにも現れない"
  else if let some why := linked.error then .error why
  else
    let via := if e.symbol == e.name then "" else s!"（シンボルは `{e.symbol}`）"
    .ok (if linked.inside.contains e.symbol then s!"ランタイムのオブジェクトファイルの定義とリンクできた{via}" else s!"Cライブラリの定義とリンクできた{via}")

/-- 定義の無い関数を呼び出すIRになっていれば、その名前を返す -/
def callsMissing (missing : List String) (ir : List String) : List String := ir.filter missing.contains

/-- 書き方のプログラムの検査（`missing` は、定義の無いシンボル） -/
def tryProgram (ctx : ToolCtx) (opt : Nat) (missing : List String) (p : Program) : IO (Row × Used) := do
  let dir := ctx.work / s!"O{opt}"
  let name := s!"calls_{p.tag}"
  let source := (dir / s!"{name}.cm").toString
  let failed (why : String) : Row × Used := (row opt name (some why) "", {})
  let out ← compileRun { cm := ctx.cm, dir, opt } name p.source
  if let some why := out.compileError then return failed why
  if out.run.code != some 0 || out.run.stdout != "\n".intercalate p.expect ++ "\n" then
    return failed s!"出力が違う: {firstLines (out.run.stdout ++ out.run.stderr)}"
  let mir ← run ctx.cm #["compile", "--mir-opt", s!"-O{opt}", "-o", (dir / s!"{name}-mir").toString, source] (timeoutMs := 120000) (env := cleanEnv)
  if mir.code != some 0 then return failed s!"MIRを出せない: {firstLines (mir.stderr ++ mir.stdout)}"
  match ← emitIr ctx.cm (dir / s!"{name}-ir") opt source with
  | .error why => return failed why
  | .ok ir =>
    let used : Used := { mir := usedInMir mir.stdout, ir := usedIn ir }
    let bad := callsMissing missing used.ir
    let count := (used.ir.filter fun n => n.startsWith "__builtin_" || n.startsWith "cm_").length
    return (row opt name (if bad.isEmpty then none else some s!"定義の無い関数を呼び出す: {", ".intercalate bad}")
      s!"リンクできて、{p.expect.length} 行の出力が一致した。LLVM IRに現れるランタイムの関数は {count} 個で、定義の無い関数は現れない", used)

def check (ctx : ToolCtx) : IO (List Row) := do
  let text ← IO.FS.readFile tablePath
  match readTable text with
  | .error why => return ctx.opts.map fun opt => row opt "table_rows" (some why) ""
  | .ok entries =>
    let symbols := Gen.dedup (entries.map (·.symbol))
    let mut rows : List Row := []
    for opt in ctx.opts do
      let linked ← link System.Platform.isOSX { cm := ctx.cm, dir := ctx.work / s!"O{opt}", opt } symbols []
      let tried ← parMap ctx.jobs programs (tryProgram ctx opt linked.missing)
      let used : Used := { mir := distinct (tried.flatMap (·.2.mir)), ir := distinct (tried.flatMap (·.2.ir)) }
      let judged := entries.map fun e => match judge linked used e with
        | .error why => row opt e.name (some why) ""
        | .ok proof => row opt e.name none proof
      rows := rows ++ (tableFaults text entries).map (fun (name, fault, proof) => row opt name fault proof) ++ judged ++ tried.map (·.1)
    return rows

/-! ## 誤りを検出できることの確認 -/

/-- 存在しない関数の名前 -/
def absent : String := "cm_no_such_runtime_function"

def negatives (ctx : ToolCtx) : IO (List Negative) := do
  let text ← IO.FS.readFile tablePath
  let entries := (readTable text).toOption.getD []
  let last := entries.getLast?.getD default
  let kept := entries.reverse.take 5
  let linked ← link System.Platform.isOSX { cm := ctx.cm, dir := ctx.work / "negative", opt := 0 } (Gen.dedup (kept.map (·.symbol)) ++ [absent]) []
  let extra : Entry := { name := absent, symbol := absent }
  let wrong (used : Used) (e : Entry) : Bool := match judge linked used e with | .error _ => true | .ok _ => false
  let faults (text : String) := ((tableFaults text ((readTable text).toOption.getD [])).filter (·.2.1.isSome)).map (·.1)
  let mk (name why : String) (detected : Bool) : Negative := { name, why, detected, detail := if detected then "想定どおりに判定した" else "想定と違う判定になった" }
  return [
    mk "unused" "定義の無い関数を表に足す（呼び出しは生成されない）" (wrong {} extra && kept.length == 5 && kept.all (!wrong {} ·)),
    mk "called" "定義の無い関数を表に足し、LLVM IRに呼び出しが現れる" (wrong { mir := [absent], ir := [absent] } extra),
    mk "expanded" "定義の無い関数が、MIRにだけ現れるときは、誤りにしない" (!wrong { mir := [absent] } extra),
    mk "lost-row" "行の書き方が変わり、1行を読み落とす" ((tableFaults text entries.dropLast).any fun (n, f, _) => n == "table_rows" && f.isSome),
    mk "swapped" "最後の行を、表の先頭にも書く" (faults (text.replace tableMark (tableMark ++ s!"\n    \{\"{last.name}\", nullptr, TypeTag::Void, \{}, 0, false},")) == ["table_order"]),
    mk "generated-call" "定義の無い関数の呼び出しを、LLVM IRの文に書く" (callsMissing ["__builtin_array_every"] (usedIn "define i32 @main() {\n  %1 = call i8 @__builtin_array_every(ptr %a, i64 3, ptr @is_int)\n}\n") == ["__builtin_array_every"]) ]

/--
検証項目。

`minCases` は、今の表の310件から、定義の無い22行を除いた数である（その行を表から消しても、下限を下回らないようにする）。
表の行の読み落としは、`table_rows` が見つける。
-/
def item : Item := { id := itemId, minCases := 288, tool := some check, negative := some negatives }

#guard programs.length == 13
#guard (Gen.dedup (programs.map (·.tag))).length == programs.length

end CmVerify.Items.Nat.RtReg01
