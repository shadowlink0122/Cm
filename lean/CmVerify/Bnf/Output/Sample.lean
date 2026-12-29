import CmVerify.Bnf.Output.Parse

/-!
# 出力の文法の例

`native.output` で読んだ結果を、決めておくIRである。
読めるIR（使う選択肢）と、壊したIR（止まる位置と、そこに書ける字句）を、`cmbnf check` が毎回確かめる（文法のファイルを読むので、`#guard` にはしない）。
小さな文法での確認（`Bnf/Output/Test.lean`）と同じ点を、LLVM IRの文法で確かめる。

読めないIRは、文法に入れていない形である（LLVMとしては正しい形も含む）。
そのほとんどは、実装が出さない形で、残りは、実装が出すが、文法の対象の外にした形（オペランドのあるインラインアセンブリで出る `volatile`）である。
文法が、入れていない形を読まないことを確かめるので、文法を広げて読めるようになった例は、実装がその形を出すことを確かめてから、消す。
-/

namespace CmVerify.Bnf.Output

/-- IRと、読んだ結果 -/
structure Sample where
  /-- 何を確かめる例か -/
  name : String
  input : String
  /-- 読めないIRの、止まる位置の行と列（入力の終わりで止まるときは、0 と 0）。読めるIRは `none` -/
  stop : Option (Nat × Nat) := none
  /-- 読めないIRの、止まる位置に書ける字句として報告されるもののうち、確かめるもの（字句に分けられないときは、空にする） -/
  expected : List String := []
  /-- 読めるIRが使う選択肢のうち、確かめるもの（`規則.名前` の形） -/
  uses : List String := []

namespace Sample

/-- 例を読む文法の名前 -/
def grammarName : String := "native.output"

/-- 行を並べたIR -/
def text (lines : List String) : String := "\n".intercalate lines ++ "\n"

/-- ターゲットの指定の2行 -/
def targets : List String := ["target datalayout = \"e-m:o-i64:64\"", "target triple = \"arm64-apple-darwin\""]

/-- 関数 `@f` の本体に、命令を書いたIR（命令は、5行目の3列目から始まる） -/
def func (lines : List String) : String :=
  text (targets ++ ["define i32 @f(i32 %a, ptr %p) {", "entry:"] ++ lines.map ("  " ++ ·) ++ ["}"])

/-- ターゲットの指定の後ろに、定義を書いたIR（定義は、3行目から始まる） -/
def defs (lines : List String) : String := text (targets ++ lines)

/-- 読めるIR -/
def ok (name input : String) (uses : List String) : Sample := { name, input, uses }

/-- 読めないIR（`line` と `col` は、止まる位置。`expected` は、そこに書ける字句） -/
def no (name input : String) (line col : Nat) (expected : List String := []) : Sample :=
  { name, input, stop := some (line, col), expected }

/-- 型の定義、グローバル変数、宣言、定義、属性の組が並ぶIR -/
def whole : String := defs [
  "",
  "%Point = type { i32, i32 }",
  "",
  "@strh = private unnamed_addr constant <{ i32, i32, i32, i32, [3 x i8] }> <{ i32 1129141041, i32 2, i32 1395741251, i32 0, [3 x i8] c\"hi\\00\" }>, align 16",
  "@count = internal global i32 0",
  "",
  "declare i32 @printf(ptr, ...)",
  "",
  "; Function Attrs: noinline",
  "define internal i32 @twice(i32 %arg0) #0 {",
  "entry:",
  "  %x = alloca i32, align 4",
  "  store i32 %arg0, ptr %x, align 4",
  "  %load = load i32, ptr %x, align 4",
  "  %add = add i32 %load, %load",
  "  br label %bb1",
  "",
  "bb1:                                              ; preds = %entry",
  "  ret i32 %add",
  "}",
  "",
  "attributes #0 = { noinline }"]

/-- 例の全て -/
def all : List Sample := [
  -- 読めるIR
  ok "モジュールの全体" whole
    ["module.Module", "target.DataLayout", "target.Triple", "type_def.Struct", "text_constant.Headered", "global_body.Text", "global_body.Internal",
     "function.Declare", "function.Define", "operation.Alloca", "instruction.Store", "operation.Load", "operation.Add", "terminator.Br", "terminator.Ret",
     "attribute_group.Group", "function_attr.Noinline"],
  ok "整数の加算" (func ["%x = add i32 %a, 1", "ret i32 %x"]) ["operation.Add", "int_constant.Number"],
  ok "名前の付いた型の引数" (func ["call void @g(%Point %a)", "ret i32 0"]) ["instruction.CallVoid", "typed_value.Named"],
  ok "inbounds の無い要素の場所" (func ["%q = getelementptr i8, ptr %p, i64 4", "ret i32 0"]) ["operation.GetElementPtr"],
  ok "分岐の3つある、ポインタの phi"
    (func ["switch i32 %a, label %three [", "  i32 0, label %one", "  i32 1, label %two", "]", "one:", "  br label %merge", "two:", "  br label %merge", "three:", "  br label %merge",
      "merge:", "  %r = phi ptr [ %p, %one ], [ null, %two ], [ %p, %three ]", "  ret i32 0"])
    ["operation.Phi", "phi_arms.Ptr", "terminator.Switch", "switch_case.Case"],
  -- `tests/common` のIRに現れない形（`docs/bnf/output-unused.txt` に書いた形）も、読める
  ok "広げ方の属性の付いた引数" (text (targets ++ ["declare i32 @abs(i8 signext, i8 zeroext, i16 signext)", "define i32 @f(i16 %a, ptr %p) {", "entry:",
      "  %r = call i16 @labs(i16 zeroext %a)", "  %s = call i8 %p(i8 signext 1)", "  ret i32 0", "}"]))
    ["declared_param.Extended", "argument.Extended", "narrow_int.I8", "narrow_int.I16", "extension.Zeroext", "extension.Signext"],
  ok "`inlinehint` と `naked` の付いた関数" (defs ["define void @g() #0 {", "entry:", "  ret void", "}", "define void @h() #1 {", "entry:", "  unreachable", "}",
      "attributes #0 = { inlinehint }", "attributes #1 = { naked noinline }"])
    ["function_attr.Inlinehint", "function_attr.Naked", "function_attr.Noinline"],
  ok "関数のアドレスを整数にした定数" (func ["store i64 ptrtoint (ptr @g to i64), ptr %p, align 8", "ret i32 0"]) ["int_constant.FunctionAddress"],
  ok "`inbounds` の無い、グローバル変数の中の場所" (func ["%v = load i64, ptr getelementptr (%Pt, ptr @g, i32 0, i32 1), align 8", "ret i32 0"])
    ["pointer_constant.Element", "element_base.Global"],
  ok "入れ子になった、グローバル変数の中の場所"
    (func ["%v = load i64, ptr getelementptr (%D, ptr getelementptr (%B, ptr getelementptr inbounds (%Top, ptr @g, i32 0, i32 1), i32 0, i32 1), i32 0, i32 1), align 8",
      "ret i32 0"])
    ["pointer_constant.Element", "element_base.Nested", "element_base.Global"],
  ok "フィールドが1個の構造体の定数と、要素が1個の配列の定数" (defs ["@one = internal global %One { i32 5 }", "@single = internal global [1 x i32] [i32 7]", "declare void @g()"])
    ["struct_constant.Fields", "array_constant.Elements"],
  ok "場合の無い switch" (func ["switch i32 %a, label %d [", "]", "d:", "  ret i32 0"]) ["terminator.Switch"],
  ok "固定の引数が1個の、可変長の関数の呼び出し" (func ["%r = call i32 (ptr, ...) @printf(ptr %p, i32 %a)", "ret i32 %r"]) ["variadic_type.Variadic"],
  ok "分岐の2つある、整数の phi"
    (func ["%c = icmp eq i32 %a, 0", "br i1 %c, label %one, label %two", "one:", "  br label %two", "two:", "  %r = phi i1 [ true, %entry ], [ false, %one ]", "  ret i32 0"])
    ["operation.Phi", "phi_arms.Int", "terminator.CondBr"],
  ok "分岐の4つある、ポインタの phi"
    (func ["switch i32 %a, label %four [", "  i32 0, label %one", "  i32 1, label %two", "  i32 2, label %three", "]", "one:", "  br label %merge", "two:", "  br label %merge",
      "three:", "  br label %merge", "four:", "  br label %merge", "merge:", "  %r = phi ptr [ %p, %one ], [ null, %two ], [ %p, %three ], [ null, %four ]", "  ret i32 0"])
    ["phi_arms.Ptr"],
  -- 実装が付けない印（LLVMとしては正しい）
  no "`add` の `nsw`" (func ["%x = add nsw i32 %a, 1", "ret i32 %x"]) 5 12 ["int_type"],
  no "`sdiv` の `exact`" (func ["%x = sdiv exact i32 %a, 2", "ret i32 %x"]) 5 13 ["int_type"],
  no "`call` の前の `tail`" (func ["%r = tail call i32 @g()", "ret i32 %r"]) 5 8 ["'call'", "'add'"],
  no "命令の後ろのメタデータ" (func ["store i32 0, ptr %p, align 4, !tbaa !1", "ret i32 0"]) 5 33,
  -- 実装は出すが、文法に入れていない形（オペランドのあるインラインアセンブリが使うローカル変数の、読み書きに付く）
  no "`load` の `volatile`" (func ["%v = load volatile i32, ptr %p, align 4", "ret i32 %v"]) 5 13 ["int_type", "'ptr'"],
  no "`store` の `volatile`" (func ["store volatile i32 %a, ptr %p, align 4", "ret i32 0"]) 5 9 ["int_type", "'ptr'"],
  -- 文法に無い命令と語
  no "文法に無い命令 `freeze`" (func ["%x = freeze i32 %a", "ret i32 %x"]) 5 8 ["'add'", "'load'", "'call'"],
  no "文法に無い命令 `fptosi`" (func ["%x = fptosi double 1.000000e+00 to i32", "ret i32 %x"]) 5 8 ["'sitofp'"],
  no "文法に無い関数の属性" (defs ["declare void @g() #0", "attributes #0 = { alwaysinline }"]) 4 19 ["'noinline'", "'inlinehint'"],
  no "文法に無いリンケージ" (defs ["@x = external global i32"]) 3 6 ["'internal'", "'private'"],
  no "型の付いたポインタ `i32*`（`*` は、字句に無い）" (func ["%v = load i32, i32* %p, align 4", "ret i32 %v"]) 5 21,
  no "`ptr` でない場所からの `load`" (func ["%v = load i32, i64 %p, align 4", "ret i32 %v"]) 5 18 ["'ptr'"],
  -- 形の崩れたIR
  no "閉じていない括弧" (func ["call void @g(i32 %a", "ret i32 0"]) 6 3 ["')'", "','"],
  no "型の無い引数（数）" (func ["call void @g(7)", "ret i32 0"]) 5 16 ["')'", "int_type", "'ptr'"],
  no "型の無い引数（名前は、型として読まれて、次の字句で止まる）" (func ["call void @g(%a)", "ret i32 0"]) 5 18 ["local"],
  no "型の無いグローバル変数" (defs ["@x = internal global 3"]) 3 22 ["int_type", "'ptr'"],
  no "文字列でもメソッドの表でもない `private` の定数" (defs ["@x = private unnamed_addr constant i32 5"]) 3 36 ["'['", "'<'"],
  no "`void` に付けた広げ方の属性" (defs ["declare zeroext void @g()"]) 3 17 ["'i8'", "'i16'"],
  no "`i32` に付けた広げ方の属性" (defs ["declare signext i32 @g()"]) 3 17 ["'i8'", "'i16'"],
  no "値を受け取る `void` の呼び出し" (func ["%r = call void @g()", "ret i32 0"]) 5 13 ["int_type", "'ptr'", "'zeroext'"],
  no "終わりの命令の無い基本ブロック" (func ["%x = add i32 %a, 1"]) 6 1 ["'ret'", "'br'", "'unreachable'"],
  no "終わりの命令の後ろの命令" (func ["ret i32 0", "%x = add i32 %a, 1"]) 6 3 ["'}'", "label"],
  no "名前の無い基本ブロック" (defs ["define void @g() {", "  ret void", "}"]) 4 3 ["label"],
  no "分岐が1つだけの phi" (func ["%r = phi i1 [ true, %entry ]", "ret i32 0"]) 6 3 ["','"],
  no "分岐が2つだけの、ポインタの phi"
    (func ["%c = icmp eq i32 %a, 0", "br i1 %c, label %one, label %two", "one:", "  br label %two", "two:", "  %r = phi ptr [ %p, %entry ], [ null, %one ]", "  ret i32 0"]) 11 5 ["','"],
  no "本体の途中で終わるIR" (text (targets ++ ["define i32 @f() {", "entry:", "  ret i32 0"])) 0 0 ["'}'", "label"],
  -- モジュールの中の並び
  no "ターゲットの指定の無いIR" (text ["define void @g() {", "entry:", "  ret void", "}"]) 1 1 ["'target'"],
  no "ターゲットの指定が1行だけのIR" (text ["target triple = \"arm64-apple-darwin\"", "declare void @g()"]) 2 1 ["'target'"],
  no "ターゲットの指定が3行あるIR" (text (targets ++ ["target triple = \"arm64-apple-darwin\"", "declare void @g()"])) 3 1 ["'declare'", "'define'", "local", "global"],
  no "関数の無いIR" (defs ["@x = internal global i32 0"]) 0 0 ["'declare'", "'define'", "global"],
  no "関数の後ろのグローバル変数" (defs ["declare void @g()", "@x = internal global i32 0"]) 4 1 ["'declare'", "'define'", "'attributes'"],
  no "IRの前の見出しの行（取り除かなければ、字句に分けられない）" (text (["=== LLVM IR (after optimization) ==="] ++ targets)) 1 5
]

/-- 位置の説明（0 行 0 列は、入力の終わり） -/
def place (pos : Nat × Nat) : String := if pos.1 == 0 then "入力の終わり" else s!"{pos.1} 行 {pos.2} 列"

/-- 例が、決めた通りに読めなければ、その説明を返す -/
def mismatch (t : Table) (lexer : Lexer) (s : Sample) : Option String :=
  match lexer.tokenize s.input.toUTF8 with
  | .error e =>
    match s.stop with
    | none => some s!"読めると決めた例「{s.name}」を、字句に分けられない（{e.line} 行 {e.col} 列の {e.char}）"
    | some pos =>
      if pos != (e.line, e.col) then some s!"例「{s.name}」が、決めた位置（{place pos}）でなく、{e.line} 行 {e.col} 列で、字句に分けられなくなった"
      else if !s.expected.isEmpty then some s!"例「{s.name}」が、決めた位置で、字句に分けられなくなった（そこに書ける字句を決めてある例は、構文の誤りで止まるはずである）"
      else none
  | .ok tokens =>
    let r := parse t tokens
    match r.stop, s.stop with
    | none, none =>
      let used := altUses t r.uses
      let names := (t.alts.zipIdx.filter fun (_, a) => used[a]! != 0).toList.map (·.1.label)
      match s.uses.filter (!names.contains ·) with
      | [] => none
      | missing => some s!"例「{s.name}」が、決めた選択肢を使っていない: {"、".intercalate missing}"
    | none, some pos => some s!"読めないと決めた例「{s.name}」が、読めた（決めた位置は {place pos}）"
    | some (index, expected), none => some s!"読めると決めた例「{s.name}」が、読めない: {Parse.describe "例" tokens index expected}"
    | some (index, expected), some pos =>
      let found := match tokens[index]? with
        | some tok => (tok.line, tok.col)
        | none => (0, 0)
      if found != pos then some s!"例「{s.name}」が、決めた位置（{place pos}）でなく、{place found}で止まった"
      else
        match s.expected.filter (!expected.contains ·) with
        | [] => none
        | missing => some s!"例「{s.name}」の止まる位置に書ける字句に、決めた字句が無い: {"、".intercalate missing}（報告した字句: {"、".intercalate expected}）"

end Sample

end CmVerify.Bnf.Output
