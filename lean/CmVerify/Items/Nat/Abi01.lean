import CmVerify.Backend.Native
import CmVerify.Gen.Generic.Build
import CmVerify.Items.Nat.Abi01.Overlap
import CmVerify.Items.Nat.Abi01.Programs
import CmVerify.Items.Nat.Abi01.Random
import CmVerify.Items.Nat.Abi01.Signatures

/-!
# NAT-ABI-01: 構造体の渡し方

Cmの関数どうしの呼び出しで、構造体の引数と戻り値の渡し方が、呼び出す側と定義する側で一致することを確かめる。
検証項目の説明は `docs/design/v0.18.0/lean-items/nat-abi-01.md` にある。

方法は、次の2つである。

- 道具を使う検査: `cm compile --lir-opt` が出すIRを読んで、関数の定義が決まりのとおりの形であることと、残った全ての呼び出しの型の並びが、呼ばれる関数と同じであることを調べる
- 実行の照合: 構造体の形ごとに、受け渡しの形（`Forms.lean`）を動かして、全てのフィールドの値を比べる
-/

namespace CmVerify.Items.Nat.Abi01

open CmVerify.Backend CmVerify.Backend.Native CmVerify.Gen CmVerify.Gen.Generic CmVerify.Report

def itemId : String := "NAT-ABI-01"

/-! ## 実行の照合 -/

/-- どの構造体にも当てはめる、受け渡しの形 -/
def forms : List (Kind → ExecCase) := [first, middle, late, give, through, store, turn, tree, method, build, generically, lambda, pointerLocal, pointerGive, pointerField, implemented, element]

/-- ジェネリック構造体か（演算子の実装と、グローバル変数の宣言は、渡し方と関係の無い理由でコンパイルできない） -/
def isGeneric (s : Shape) : Bool := s.tag.startsWith "pair_"

/-- 4バイトより狭いフィールドの後ろに、別のフィールドか引数が詰めて置かれる構造体（スタックで渡るときに、位置を取り違えやすい） -/
def packed : List String := ["i8", "i8x2", "i8x3", "i16", "i16i8", "mix8", "i64i8", "bytes16"]

/-- 1つの構造体の検査 -/
def casesOf (s : Shape) : List ExecCase :=
  let k := s.kind
  forms.map (· k) ++ [change s]
  ++ (if isGeneric s then [] else [operator k, place k])
  ++ (if s.tag == "bytes16" then [] else [castFirst k])
  ++ (if packed.contains s.tag then [] else [castLate k, castCaller k])
  -- インターフェースの値を通す呼び出しは、引数はポインタで、戻り値は値で渡るとみなされる
  ++ [if s.small then interfaceGive k else interfaceTake k]

/-- 渡し方が一致しない呼び出しの代表（1つずつ、別のプログラムにする） -/
def departures : List ExecCase :=
  let kind := fun (tag : String) => ((shapes.find? (·.tag == tag)).getD default).kind
  [castFirst (kind "bytes16"), castLate (kind "bytes16"), castCaller (kind "bytes16"),
   interfaceTake (kind "i32x2"), interfaceTake (kind "i64x2"), interfaceGive (kind "i64x2i8"), interfaceGive (kind "i64x3"),
   pointerTake (kind "i64x2"), pointerTake (kind "i64x3")]

def batches (level : Level) (seed : Nat) : List Batch :=
  shapes.map (fun s => { name := s!"shape-{s.tag}", cases := casesOf s })
  ++ (rings.map fun r => { name := s!"overlap-{r.tag}", cases := overlaps r })
  ++ grouped "random" 10 (randomCases level seed)
  ++ departures.map fun c => { name := s!"one-{c.name}", cases := [c] }

/-! ## IRの検査 -/

def row (opt : Nat) (name : String) (verdict : Except String String) : Row :=
  match verdict with
  | .ok proof => { item := itemId, case := name, opt, method := .tool, outcome := .pass, detail := proof }
  | .error why => { item := itemId, case := name, opt, method := .tool, outcome := .fail, detail := why }

/-- 関数の定義が、決まりのとおりの形か -/
def judgeRule (size : Nat) (want : List Expected) (m : Module) : Except String String :=
  match want.filterMap fun e => m.departure limit size e.name e.params e.returns e.escapes with
  | [] => .ok s!"{want.length} 個の関数の定義が、{size} バイトの構造体を{if size ≤ limit then "値で" else "ポインタで"}渡す形である"
  | whys => .error (" / ".intercalate (whys.take 3))

/-- 残った呼び出しが、呼ばれる関数と同じ型の並びか（`names` は、直接の呼び出しが残っているはずの関数、`indirect` は、値を通した呼び出しが残っているはずか） -/
def judgeCalls (names : List String) (indirect : Bool) (m : Module) : Except String String :=
  let direct := m.calls.filter (·.callee.isSome)
  let through := m.calls.filter (·.callee.isNone)
  match names.filter fun n => !direct.any (·.callee == some n) with
  | n :: _ => .error s!"`{n}` の呼び出しが、残っていない"
  | [] =>
    if indirect && through.isEmpty then .error "値を通した呼び出しが、残っていない"
    else match m.problems with
      | [] => .ok s!"直接の呼び出し {direct.length} 件と、値を通した呼び出し {through.length} 件が、呼ばれる関数と同じ型の並びである"
      | whys => .error (" / ".intercalate (whys.take 3))

/-- プログラムのIRを読む -/
def moduleOf (ctx : ToolCtx) (name source : String) (opt : Nat) : IO (Except String Module) := do
  let dir := ctx.work / s!"O{opt}" / name
  IO.FS.createDirAll dir
  let src := dir / "prog.cm"
  IO.FS.writeFile src source
  return (← emitIr ctx.cm dir opt src).map Module.of

def withModule (m : Except String Module) (judge : Module → Except String String) : Except String String := m.bind judge

/-- 引数の側を調べる構造体（値で渡す大きさのものは、どれも同じように違うので、代表の2つだけにする） -/
def takes (s : Shape) : Bool := !s.small || ["i32x2", "i64x2"].contains s.tag

/-- 戻り値の側を調べる構造体（ポインタで返す大きさのものは、代表の2つだけにする） -/
def gives (s : Shape) : Bool := s.small || ["i64x2i8", "i64x3"].contains s.tag

/-- 1つの形のプログラムを調べる -/
def inspect (ctx : ToolCtx) (s : Shape) (opt : Nat) : IO (List Row) := do
  let want := expected s.tag
  let m ← moduleOf ctx s!"direct-{s.tag}" (direct s.kind) opt
  let named := (want.filter (!·.escapes)).map (·.name)
  let through := fun (name : String) (gives : Bool) => do
    let m ← moduleOf ctx s!"{name}-{s.tag}" (throughInterface s.kind gives) opt
    return [row opt s!"interface_{name}_{s.tag}" (withModule m (judgeCalls [s!"load_{s.tag}"] true))]
  let taken ← if takes s then through "take" false else pure []
  let given ← if gives s then through "give" true else pure []
  return [row opt s!"rule_{s.tag}" (withModule m (judgeRule s.kind.size want)), row opt s!"calls_{s.tag}" (withModule m (judgeCalls named true))] ++ taken ++ given

/-! ## 2つのモジュールに分けたプログラム -/

def judgeRun (compile : ProcOut) (run : Option ProcOut) : Except String String :=
  match compile.code, run with
  | some 0, some r =>
    if r.code == some 0 && r.stdout == String.join (splitWant.map (· ++ "\n")) then .ok s!"期待どおりの {splitWant.length} 行を出力した"
    else .error s!"出力か終了コードが違う（終了コード {r.code.map toString |>.getD "時間切れ"}）: {firstLines (r.stdout ++ r.stderr)}"
  | some 0, none => .error "コンパイルは成功を返したが、実行ファイルが無い"
  | code, _ => .error s!"コンパイルできない（終了コード {code.map toString |>.getD "時間切れ"}）: {firstLines (compile.stderr ++ compile.stdout)}"

/-- モジュールを分けたプログラムを動かす（`apart` なら、モジュールごとにオブジェクトファイルを作る経路を使う） -/
def performModules (ctx : ToolCtx) (apart : Bool) (opt : Nat) : IO Row := do
  let name := if apart then "modules_apart" else "modules_whole"
  let top := ctx.work / s!"O{opt}" / name
  IO.FS.createDirAll top
  -- 動かすフォルダを変えるので、絶対パスにする（分割の経路のキャッシュは、動かしたフォルダの下にできる）
  let dir ← IO.FS.realPath top
  IO.FS.writeFile (dir / "own.cm") ownModule
  IO.FS.writeFile (dir / "main.cm") mainModule
  let exe := dir / "main"
  let c ← run ctx.cm #["compile", s!"-O{opt}", "-o", exe.toString, (dir / "main.cm").toString] (cwd := some dir) (timeoutMs := 120000)
    (env := cleanEnv ++ #[("CM_MODULE_CODEGEN", if apart then some "1" else none)])
  let r ← if ← exe.pathExists then some <$> run exe.toString #[] (timeoutMs := 20000) (env := cleanEnv) else pure none
  return row opt name (judgeRun c r)

def check (ctx : ToolCtx) : IO (List Row) := do
  let tasks : List (IO (List Row)) := (shapes.flatMap fun s => ctx.opts.map fun opt => inspect ctx s opt) ++
    ([false, true].flatMap fun apart => ctx.opts.map fun opt => return [← performModules ctx apart opt])
  return (← parMap ctx.jobs tasks id).flatten

/-! ## 誤りを検出できることの確認 -/

/-- 正しいIRの例（`S2` は16バイト、`S3` は24バイト） -/
def sample : String := "\n".intercalate [
  "%S2 = type { i64, i64 }",
  "%S3 = type { i64, i64, i64 }",
  "@table = private constant [2 x ptr] [ptr @held, ptr null]",
  "define internal i64 @take2(%S2 %arg0) {",
  "  %1 = call i64 @take3(ptr nonnull %local_1)",
  "define internal i64 @take3(ptr %arg0) {",
  "  %2 = tail call noundef %S2 @make2(i64 3)",
  "define internal %S2 @make2(i64 %arg0) {",
  "  call void @make3(ptr nonnull %local_9, i64 3)",
  "define internal void @make3(ptr noalias sret(%S3) %arg0, i64 %0) {",
  "  %3 = call %S3 %fn(i64 1)",
  "define internal %S3 @held(i64 %arg0) {",
  "  %4 = call i64 @take2(%S2 %v)"]

def judgeSample (ir : String) : Bool :=
  let m := Module.of ir
  let ok := fun | Except.ok (_ : String) => true | .error _ => false
  ok (judgeRule 16 [{ name := "take2", params := [none], returns := some "i64" }, { name := "make2", params := [some "i64"], returns := none }] m)
    && ok (judgeRule 24 [{ name := "take3", params := [none], returns := some "i64" }, { name := "make3", params := [some "i64"], returns := none }, { name := "held", params := [some "i64"], returns := none, escapes := true }] m)
    && ok (judgeCalls ["take2", "take3", "make2", "make3"] true m)

def negatives (_ : ToolCtx) : IO (List Negative) := do
  let mk (name why : String) (detected : Bool) : Negative := { name, why, detected, detail := if detected then "想定どおりに判定した" else "想定と違う判定になった" }
  let swap (name why old new : String) : Negative := mk name why (Str.hasSub sample old && !judgeSample (sample.replace old new))
  let ended (code : UInt32) (stdout : String) : ProcOut := { code := some code, stdout, stderr := "" }
  let good := String.join (splitWant.map (· ++ "\n"))
  let runs (compile : ProcOut) (run : Option ProcOut) : Bool := match judgeRun compile run with | .ok _ => true | .error _ => false
  return [
    mk "right" "正しいIR" (judgeSample sample),
    swap "call-pointer" "値で受け取る関数へ、ポインタを渡している" "@take2(%S2 %v)" "@take2(ptr %v)",
    swap "call-value" "ポインタで受け取る関数へ、値を渡している" "@take3(ptr nonnull %local_1)" "@take3(%S3 %v)",
    swap "call-other" "同じ大きさの、別の型の構造体を渡している" "@take2(%S2 %v)" "@take2(%T2 %v)",
    swap "call-fewer" "引数が足りない" "@make3(ptr nonnull %local_9, i64 3)" "@make3(i64 3)",
    swap "call-result" "戻り値の型が違う" "noundef %S2 @make2" "noundef i64 @make2",
    swap "call-hidden" "隠した出力用のポインタを使う関数から、値を受け取っている" "void @make3(ptr nonnull %local_9, i64 3)" "%S3 @make3(ptr nonnull %local_9, i64 3)",
    swap "call-value-pointer" "関数ポインタの値を、隠した出力用のポインタを使う形で呼んでいる" "%3 = call %S3 %fn(i64 1)" "call void %fn(ptr %r, i64 1)",
    swap "unknown" "定義も宣言も無い関数を呼んでいる" "@take2(%S2 %v)" "@take9(%S2 %v)",
    swap "rule-pointer" "16バイトの構造体を、ポインタで受け取っている" "@take2(%S2 %arg0)" "@take2(ptr %arg0)",
    swap "rule-value" "24バイトの構造体を、値で受け取っている" "@take3(ptr %arg0)" "@take3(%S3 %arg0)",
    swap "rule-return" "24バイトの構造体を、値で返している" "void @make3(ptr noalias sret(%S3) %arg0, i64 %0)" "%S3 @make3(i64 %0)",
    swap "rule-hidden" "16バイトの構造体を、隠した出力用のポインタで返している" "%S2 @make2(i64 %arg0)" "void @make2(ptr sret(%S2) %arg0, i64 %0)",
    swap "rule-no-sret" "隠した出力用のポインタに、`sret` が無い" "noalias sret(%S3) %arg0" "noalias %arg0",
    swap "rule-size" "型の大きさが、期待と違う" "%S3 = type { i64, i64, i64 }" "%S3 = type { i64, i64, i32, i64 }",
    swap "rule-address" "アドレスを取られた関数が、隠した出力用のポインタで返している" "%S3 @held(i64 %arg0)" "void @held(ptr sret(%S3) %arg0, i64 %0)",
    swap "missing" "関数の定義が無い" "@make2(i64 %arg0)" "@make8(i64 %arg0)",
    swap "no-call" "呼び出しが残っていない" "%4 = call i64 @take2(%S2 %v)" "ret void",
    swap "unreadable" "読めない呼び出しがある" "%4 = call i64 @take2(%S2 %v)" "%4 = call i64 bitcast @take2(%S2 %v)",
    mk "run" "2つのモジュールに分けたプログラムの、出力か終了コードが違う"
      (runs (ended 0 "") (some (ended 0 good)) && !runs (ended 0 "") (some (ended 1 good)) && !runs (ended 0 "") (some (ended 0 (good ++ "x\n"))) && !runs (ended 1 "") none && !runs (ended 0 "") none)]

/-- 検証項目 -/
def item : Item := { id := itemId, minCases := 1027, exec := batches, tool := some check, negative := some negatives }

/-- 1つの最適化レベルを確かめるときの、道具を使う検査の数 -/
def toolCases : Nat := 2 * shapes.length + (shapes.filter takes).length + (shapes.filter gives).length + 2

#guard ((batches .quick 1).map (·.cases.length)).sum + toolCases == item.minCases
#guard judgeSample sample

end CmVerify.Items.Nat.Abi01
