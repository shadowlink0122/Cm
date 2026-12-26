import CmVerify.Target.Llvm.Ast
import CmVerify.Target.Llvm.Sem

/-!
# LLVM IRの関数をLeanの定義に変換する

ループの無い関数を、分岐ごとの経路の木にしてから、Leanの式として書き出す。
書き出した定義は `CmVerify.Llvm` の意味論（`Sem.lean`）とLeanの `BitVec` の演算だけを使う。

- 値は「式」と「poison かどうかの条件」の組で追う
- ポインタの値は、アドレスを表す整数として扱う（`alloca` で取った場所のアドレスは、アドレスの値を決められないので、整数として使う形には対応しない）
- 未定義の動作になる条件は、経路に沿って論理和で積み上げる
- `alloca` で取った場所は、アドレスが `load` と `store` にしか使われない場合だけ、変数として扱う
- 同じモジュールで定義された関数の呼び出しは、本体をその場に展開する
- `puts` で出した文字列と `exit` の終了コードを、経路の終わりに記録する

対応していない命令、ループ、アドレスのそれ以外の使い方があれば、変換を失敗させる（証明しなかったものとして報告する）。

経路の終わりから、次の5つの関数を書き出す。

- `bad`: 未定義の動作になるか、poison を返すか、poison の終了コードで終わる
- `exits`: `exit` で終わる
- `code`: `exit` に渡した終了コード
- `printed`: 出力した文字列の並びの番号（`0` は何も出力しない）
- `ret`: 戻り値
-/

namespace CmVerify.Llvm.Translate

open CmVerify.Llvm

/-- 記号の値 -/
inductive SVal where
  /-- `iN`（`N > 1`）の値と、ポインタの値（アドレス）。`e` はLeanの式、`p` は poison になる条件のLeanの式 -/
  | bv (w : Nat) (e : String) (p : String)
  /-- `i1` の値（LeanのBoolの式） -/
  | b1 (e : String) (p : String)
  /-- 文字列の定数のアドレス -/
  | str (s : String)
  /-- `alloca` で取った場所 -/
  | slot (name : String)
  /-- 使えない値（使うと変換を失敗させる） -/
  | opaque (why : String)
  deriving Repr, Inhabited

/-- 経路の木 -/
inductive Tree where
  /-- `let name := e` -/
  | bind (name : String) (e : String) (body : Tree)
  /-- 条件で分かれる -/
  | ite (c : String) (t f : Tree)
  /-- 関数から戻る -/
  | ret (v : SVal) (ub : String) (out : List String)
  /-- `exit` を呼んで終わる -/
  | exit (code : SVal) (ub : String) (out : List String)
  /-- `unreachable` に達する（未定義の動作） -/
  | unreach (out : List String)
  deriving Repr, Inhabited

/-- 経路に沿った状態 -/
structure St where
  /-- SSAの値 -/
  vals : List (String × SVal)
  /-- `alloca` の場所と、今の値 -/
  slots : List (String × Option SVal)
  /-- ここまでに未定義の動作になる条件 -/
  ub : String
  /-- ここまでに出力した文字列 -/
  out : List String
  /-- 経路で通ったブロック（ループの検出に使う） -/
  visited : List String
  /-- `let` の名前の番号 -/
  fresh : Nat
  deriving Inhabited

abbrev M := Except String

/-- `a || b`（どちらかが `false` なら簡単にする） -/
def orE (a b : String) : String :=
  if a == "false" then b else if b == "false" then a else s!"({a} || {b})"

/-- 2の補数の定数を `n#w` の形にする -/
def constBv (w : Nat) (v : Int) : String :=
  s!"{(v % (2 ^ w : Int)).toNat}#{w}"

/-- 新しい `let` の名前 -/
def freshName (st : St) (pre : String) : String × St :=
  (s!"{pre}{st.fresh}", { st with fresh := st.fresh + 1 })

/-- 被演算子の値を求める（`w` は型の幅） -/
def operand (m : Module) (st : St) (w : Nat) (o : Operand) : M SVal :=
  match o with
  | .local n =>
    match st.vals.lookup n with
    | some v => pure v
    | none => throw s!"定義されていない値: %{n}"
  | .const v => pure (if w == 1 then .b1 (if v != 0 then "true" else "false") "false" else .bv w (constBv w v) "false")
  | .poison | .undef => pure (if w == 1 then .b1 "false" "true" else .bv w s!"0#{w}" "true")
  | .global g =>
    match m.findString? g with
    | some s => pure (.str s)
    | none => pure (.opaque s!"@{g}")
  | .null => pure (.bv ptrWidth (constBv ptrWidth 0) "false")
  | .other s => throw s!"読めない被演算子: {s}"

/-- 整数の値（`iN`、`N > 1`）か、ポインタの値（アドレス）として取り出す -/
def asBv (v : SVal) : M (Nat × String × String) :=
  match v with
  | .bv w e p => pure (w, e, p)
  | .slot n => throw s!"alloca の場所（%{n}）のアドレスを、値として使う形には対応していない"
  | _ => throw s!"整数の値ではない: {reprStr v}"

/-- 真偽値（`i1`）として取り出す -/
def asB1 (v : SVal) : M (String × String) :=
  match v with
  | .b1 e p => pure (e, p)
  | _ => throw s!"i1 の値ではない: {reprStr v}"

/-- 型の幅（ポインタは、アドレスの幅） -/
def widthOf (t : Ty) : M Nat :=
  match t with
  | .int w => pure w
  | .ptr => pure ptrWidth
  | _ => throw s!"整数の型ではない: {reprStr t}"

/-- `getelementptr` の添字1つ分のバイト数 -/
def strideOf (t : Ty) : M Nat :=
  match t with
  | .int 1 | .int 8 => pure 1
  | .int 16 => pure 2
  | .int 32 => pure 4
  | .int 64 => pure 8
  | .ptr => pure (ptrWidth / 8)
  | _ => throw s!"getelementptr の型の大きさが分からない: {reprStr t}"

/--
関数の外へ渡せる値かどうかを確かめる。
`alloca` の場所と文字列の定数のアドレスは、値を決められないので、関数の実引数と戻り値には対応しない。
-/
def escaping (what : String) (v : SVal) : M SVal :=
  match v with
  | .slot n => throw s!"alloca の場所（%{n}）のアドレスを、{what}にする形には対応していない"
  | .str _ => throw s!"文字列の定数のアドレスを、{what}にする形には対応していない"
  | _ => pure v

/-- 値を受け取るときの `let`。値と poison の条件に名前を付けて、式が大きくならないようにする -/
def bindVal (st : St) (dst : String) (v : SVal) (k : St → M Tree) : M Tree := do
  let (n, st) := freshName st "v"
  let (p, st) := freshName st "p"
  let mkTree := fun (e pe : String) (v' : SVal) => do
    let st' := { st with vals := (dst, v') :: st.vals }
    let body ← k st'
    if pe == "false" then pure (Tree.bind n e body)
    else pure (Tree.bind n e (Tree.bind p pe body))
  match v with
  | .bv w e pe => mkTree e pe (.bv w n (if pe == "false" then "false" else p))
  | .b1 e pe => mkTree e pe (.b1 n (if pe == "false" then "false" else p))
  | other => k { st with vals := (dst, other) :: st.vals }

/-- 未定義の動作になる条件を足す -/
def addUb (st : St) (u : String) (k : St → M Tree) : M Tree := do
  if u == "false" then k st
  else
    let (n, st) := freshName st "u"
    let body ← k { st with ub := n }
    pure (Tree.bind n (orE st.ub u) body)

/-- 二項演算の値、poison の条件、未定義の動作の条件 -/
def binExpr (op : String) (flags : List String) (a b : String) : M (String × String × String) :=
  let has := fun (f : String) => flags.contains f
  let flag := fun (f : String) (cond : String) => if has f then cond else "false"
  match op with
  | "add" => pure (s!"({a} + {b})",
      orE (flag "nsw" s!"(Llvm.addNswPoison {a} {b})") (flag "nuw" s!"(Llvm.addNuwPoison {a} {b})"), "false")
  | "sub" => pure (s!"({a} - {b})",
      orE (flag "nsw" s!"(Llvm.subNswPoison {a} {b})") (flag "nuw" s!"(Llvm.subNuwPoison {a} {b})"), "false")
  | "mul" => pure (s!"({a} * {b})",
      orE (flag "nsw" s!"(Llvm.mulNswPoison {a} {b})") (flag "nuw" s!"(Llvm.mulNuwPoison {a} {b})"), "false")
  | "udiv" => pure (s!"(BitVec.udiv {a} {b})", flag "exact" s!"(Llvm.udivExactPoison {a} {b})", s!"(Llvm.udivUb {b})")
  | "sdiv" => pure (s!"(BitVec.sdiv {a} {b})", flag "exact" s!"(Llvm.sdivExactPoison {a} {b})", s!"(Llvm.sdivUb {a} {b})")
  | "urem" => pure (s!"(BitVec.umod {a} {b})", "false", s!"(Llvm.udivUb {b})")
  | "srem" => pure (s!"(BitVec.srem {a} {b})", "false", s!"(Llvm.sdivUb {a} {b})")
  | "and" => pure (s!"({a} &&& {b})", "false", "false")
  | "or" => pure (s!"({a} ||| {b})", "false", "false")
  | "xor" => pure (s!"({a} ^^^ {b})", "false", "false")
  | "shl" => pure (s!"({a} <<< {b})",
      orE s!"(Llvm.shiftPoison {b})" (orE (flag "nsw" s!"(Llvm.shlNswPoison {a} {b})") (flag "nuw" s!"(Llvm.shlNuwPoison {a} {b})")), "false")
  | "lshr" => pure (s!"({a} >>> {b})",
      orE s!"(Llvm.shiftPoison {b})" (flag "exact" s!"(Llvm.lshrExactPoison {a} {b})"), "false")
  | "ashr" => pure (s!"(BitVec.sshiftRight' {a} {b})",
      orE s!"(Llvm.shiftPoison {b})" (flag "exact" s!"(Llvm.ashrExactPoison {a} {b})"), "false")
  | _ => throw s!"対応していない二項演算: {op}"

/-- `icmp` の式 -/
def icmpExpr (pred : String) (a b : String) : M String :=
  match pred with
  | "eq" => pure s!"({a} == {b})"
  | "ne" => pure s!"({a} != {b})"
  | "ult" => pure s!"(BitVec.ult {a} {b})"
  | "ule" => pure s!"(BitVec.ule {a} {b})"
  | "ugt" => pure s!"(BitVec.ult {b} {a})"
  | "uge" => pure s!"(BitVec.ule {b} {a})"
  | "slt" => pure s!"(BitVec.slt {a} {b})"
  | "sle" => pure s!"(BitVec.sle {a} {b})"
  | "sgt" => pure s!"(BitVec.slt {b} {a})"
  | "sge" => pure s!"(BitVec.sle {b} {a})"
  | _ => throw s!"対応していない比較: {pred}"

/-- 型の既定の値（その経路では意味を持たない場所に入れる） -/
def dummyOf (w : Nat) : String := if w == 1 then "false" else s!"0#{w}"

mutual

/-- 命令の並びを実行する -/
def runInsts (fuel : Nat) (m : Module) (insts : List Inst) (st : St) (k : St → M Tree) : M Tree :=
  match fuel with
  | 0 => throw "展開の上限に達した"
  | fuel + 1 =>
  match insts with
  | [] => k st
  | i :: rest =>
    let next := fun (st' : St) => runInsts fuel m rest st' k
    match i with
    | .bin dst op flags ty a b => do
      let w ← widthOf ty
      let va ← operand m st w a
      let vb ← operand m st w b
      if w == 1 then
        let (ea, pa) ← asB1 va
        let (eb, pb) ← asB1 vb
        let e ← match op with
          | "and" => pure s!"({ea} && {eb})"
          | "or" => pure s!"({ea} || {eb})"
          | "xor" => pure s!"(Bool.xor {ea} {eb})"
          | _ => throw s!"i1 に対応していない演算: {op}"
        bindVal st dst (.b1 e (orE pa pb)) next
      else
        let (_, ea, pa) ← asBv va
        let (_, eb, pb) ← asBv vb
        let (e, pe, u) ← binExpr op flags ea eb
        -- 除数が poison なら未定義の動作になり、被除数が poison なら結果が poison になる
        let isDiv := ["udiv", "sdiv", "urem", "srem"].contains op
        let u' := if isDiv then orE pb u else u
        let p' := if isDiv then orE pa pe else orE (orE pa pb) pe
        addUb st u' fun st => bindVal st dst (.bv w e p') next
    | .icmp dst pred ty a b => do
      let w ← widthOf ty
      let va ← operand m st w a
      let vb ← operand m st w b
      if w == 1 then
        let (ea, pa) ← asB1 va
        let (eb, pb) ← asB1 vb
        let e ← match pred with
          | "eq" => pure s!"({ea} == {eb})"
          | "ne" => pure s!"({ea} != {eb})"
          | _ => throw s!"i1 に対応していない比較: {pred}"
        bindVal st dst (.b1 e (orE pa pb)) next
      else
        let (_, ea, pa) ← asBv va
        let (_, eb, pb) ← asBv vb
        let e ← icmpExpr pred ea eb
        bindVal st dst (.b1 e (orE pa pb)) next
    | .select dst c ty a b => do
      let w ← widthOf ty
      let (ec, pc) ← asB1 (← operand m st 1 c)
      let va ← operand m st w a
      let vb ← operand m st w b
      let pSel := fun (pa pb : String) =>
        if pa == "false" && pb == "false" then pc else orE pc s!"(if {ec} then {pa} else {pb})"
      match va, vb with
      | .b1 ea pa, .b1 eb pb => bindVal st dst (.b1 s!"(if {ec} then {ea} else {eb})" (pSel pa pb)) next
      | .bv _ ea pa, .bv _ eb pb => bindVal st dst (.bv w s!"(if {ec} then {ea} else {eb})" (pSel pa pb)) next
      | _, _ => throw "select の値の型が合わない"
    | .cast dst op src a dstTy => do
      let ws ← widthOf src
      let wd ← widthOf dstTy
      let va ← operand m st ws a
      match op with
      | "trunc" =>
        let (_, ea, pa) ← asBv va
        if wd == 1 then bindVal st dst (.b1 s!"(BitVec.getLsbD {ea} 0)" pa) next
        else bindVal st dst (.bv wd s!"(BitVec.setWidth {wd} {ea})" pa) next
      | "zext" =>
        if ws == 1 then
          let (ea, pa) ← asB1 va
          bindVal st dst (.bv wd s!"(if {ea} then 1#{wd} else 0#{wd})" pa) next
        else
          let (_, ea, pa) ← asBv va
          bindVal st dst (.bv wd s!"(BitVec.setWidth {wd} {ea})" pa) next
      | "sext" =>
        if ws == 1 then
          let (ea, pa) ← asB1 va
          bindVal st dst (.bv wd s!"(if {ea} then BitVec.allOnes {wd} else 0#{wd})" pa) next
        else
          let (_, ea, pa) ← asBv va
          bindVal st dst (.bv wd s!"(BitVec.signExtend {wd} {ea})" pa) next
      -- 幅が違うときは、どちらの向きの変換も、ゼロ拡張か切り詰めになる
      | "ptrtoint" | "inttoptr" =>
        if ws == 1 || wd == 1 then throw s!"i1 との {op} には対応していない"
        let (_, ea, pa) ← asBv va
        bindVal st dst (.bv wd s!"(BitVec.setWidth {wd} {ea})" pa) next
      | _ => throw s!"対応していない変換: {op}"
    | .gep dst flags elem base idxTy idx => do
      -- `inbounds` の条件は、指している領域の範囲で決まるので、アドレスだけからは確かめられない
      if !flags.isEmpty then throw s!"{" ".intercalate flags} の付いた getelementptr には対応していない"
      let size ← strideOf elem
      let w ← widthOf idxTy
      let (_, eb, pb) ← asBv (← operand m st ptrWidth base)
      let (_, ei, pi) ← asBv (← operand m st w idx)
      bindVal st dst (.bv ptrWidth s!"(Llvm.gepAddr {eb} {size} {ei})" (orE pb pi)) next
    | .alloca dst _ =>
      next { st with vals := (dst, .slot dst) :: st.vals, slots := (dst, none) :: st.slots }
    | .store ty v p => do
      let w ← widthOf ty
      let vv ← operand m st w v
      match ← operand m st 0 p with
      | .slot s => next { st with slots := (s, some vv) :: st.slots.filter (·.1 != s) }
      | _ => throw "alloca 以外への store には対応していない"
    | .load dst ty p => do
      let w ← widthOf ty
      match ← operand m st 0 p with
      | .slot s =>
        match st.slots.lookup s with
        | some (some v) =>
          match v with
          | .bv w' _ _ => if w' == w then bindVal st dst v next else throw "load と store の幅が違う"
          | .b1 _ _ => if w == 1 then bindVal st dst v next else throw "load と store の幅が違う"
          | _ => throw "整数でない値の load には対応していない"
        -- まだ store していない場所を読むと、値は決まらない（poison として扱う）
        | some none => bindVal st dst (if w == 1 then .b1 "false" "true" else .bv w s!"0#{w}" "true") next
        | none => throw s!"知らない場所の load: %{s}"
      | _ => throw "alloca 以外からの load には対応していない"
    | .call dst _ callee args => do
      if callee == "puts" then
        match args with
        | [(_, a)] =>
          match ← operand m st 0 a with
          | .str s => next { st with vals := (dst, .opaque "puts の戻り値") :: st.vals, out := st.out ++ [s] }
          | _ => throw "puts の引数が文字列の定数ではない"
        | _ => throw "puts の引数の数が違う"
      else if callee == "exit" then
        match args with
        | [(ty, a)] =>
          let w ← widthOf ty
          let v ← operand m st w a
          pure (.exit v st.ub st.out)
        | _ => throw "exit の引数の数が違う"
      else
        match m.findFunc? callee with
        | none => throw s!"対応していない関数の呼び出し: @{callee}"
        | some g => do
          let vals ← (args.zip g.params).mapM fun ((ty, a), (_, pn)) => do
            let w ← widthOf ty
            pure (pn, ← escaping "関数の実引数" (← operand m st w a))
          if args.length != g.params.length then throw s!"@{callee} の引数の数が違う"
          let callee_st := { st with vals := vals, slots := [], visited := [] }
          runFunc fuel m g callee_st fun rv st' =>
            next { st with vals := (dst, rv) :: st.vals, ub := st'.ub, out := st'.out, fresh := st'.fresh }
    | .phi _ _ _ => throw "ブロックの先頭以外の phi"
    | .unknown s => throw s!"対応していない命令: {s}"

/-- ブロックを実行する（`pred` は前のブロックの名前） -/
def runBlock (fuel : Nat) (m : Module) (f : Func) (label pred : String) (st : St) (k : SVal → St → M Tree) : M Tree :=
  match fuel with
  | 0 => throw "展開の上限に達した"
  | fuel + 1 => do
    let some blk := f.findBlock? label
      | throw s!"ブロックが無い: {label}"
    if st.visited.contains label then throw s!"ループには対応していない（@{f.name} の {label}）"
    let st := { st with visited := label :: st.visited }
    -- 先頭の phi は、前のブロックに応じた値を同時に選ぶ
    let phis := blk.insts.filterMap fun i => match i with
      | .phi dst ty inc => some (dst, ty, inc)
      | _ => none
    let insts := blk.insts.filter fun i => match i with
      | .phi _ _ _ => false
      | _ => true
    let chosen ← phis.mapM fun (dst, ty, inc) => do
      let w ← widthOf ty
      match inc.find? (·.2 == pred) with
      | some (v, _) => pure (dst, ← operand m st w v)
      | none => throw s!"phi に前のブロック {pred} が無い"
    let st := { st with vals := chosen ++ st.vals }
    runInsts fuel m insts st fun st => do
      match blk.term with
      | .ret ty (some v) => do
        let w ← widthOf ty
        k (← escaping "関数の戻り値" (← operand m st w v)) st
      | .ret _ none => k (.opaque "void") st
      | .br t => runBlock fuel m f t label st k
      | .condBr c t e => do
        let (ec, pc) ← asB1 (← operand m st 1 c)
        addUb st pc fun st => do
          let tt ← runBlock fuel m f t label st k
          let te ← runBlock fuel m f e label st k
          pure (.ite ec tt te)
      | .switch ty v d cases => do
        let w ← widthOf ty
        let (_, ev, pv) ← asBv (← operand m st w v)
        addUb st pv fun st => do
          let td ← runBlock fuel m f d label st k
          cases.reverse.foldlM (init := td) fun acc (c, l) => do
            let tl ← runBlock fuel m f l label st k
            pure (.ite s!"({ev} == {constBv w c})" tl acc)
      | .unreachable => pure (.unreach st.out)
      | .unknown s => throw s!"対応していない終端: {s}"

/-- 関数を入口のブロックから実行する -/
def runFunc (fuel : Nat) (m : Module) (f : Func) (st : St) (k : SVal → St → M Tree) : M Tree :=
  match fuel with
  | 0 => throw "展開の上限に達した"
  | fuel + 1 =>
    match f.blocks.head? with
    | none => throw s!"@{f.name} にブロックが無い"
    | some entry => runBlock fuel m f entry.label "" st k

end

/-- Leanの識別子に使える名前にする -/
def paramName (n : String) : String :=
  "a_" ++ String.ofList (n.toList.map fun c => if c.isAlphanum then c else '_')

/-- 変換の結果 -/
structure Result where
  /-- 仮引数（名前、幅）。幅 `1` は `Bool` -/
  params : List (String × Nat)
  /-- 戻り値の幅 -/
  retW : Nat
  tree : Tree
  /-- 出力した文字列の並びの一覧（番号は位置 + 1） -/
  outs : List (List String)

/-- 木の中の出力の並びを集める -/
def collectOuts : Tree → List (List String) → List (List String)
  | .bind _ _ b, acc => collectOuts b acc
  | .ite _ t f, acc => collectOuts f (collectOuts t acc)
  | .ret _ _ out, acc | .exit _ _ out, acc | .unreach out, acc =>
    if out.isEmpty || acc.contains out then acc else acc ++ [out]

/-- 関数を変換する -/
def translate (m : Module) (name : String) (fuel : Nat := 10000) : M Result := do
  let some f := m.findFunc? name
    | throw s!"関数 @{name} がIRに無い"
  let retW ← widthOf f.ret
  let params ← f.params.mapM fun (ty, n) => do pure (n, ← widthOf ty)
  let vals := params.map fun (n, w) =>
    (n, if w == 1 then SVal.b1 (paramName n) "false" else SVal.bv w (paramName n) "false")
  let st : St := { vals, slots := [], ub := "false", out := [], visited := [], fresh := 0 }
  let tree ← runFunc fuel m f st fun v st => pure (.ret v st.ub st.out)
  pure { params := params.map fun (n, w) => (paramName n, w), retW, tree, outs := collectOuts tree [] }

/-- 出力の並びの番号（何も出力しなければ `0`） -/
def Result.outId (r : Result) (out : List String) : Nat :=
  if out.isEmpty then 0
  else match r.outs.findIdx? (· == out) with
    | some i => i + 1
    | none => r.outs.length + 1

/-- 経路の終わりごとの式を木に沿って書き出す -/
def render (leaf : Tree → String) : Tree → String
  | .bind n e b => s!"let {n} := {e}; {render leaf b}"
  | .ite c t f => s!"(if {c} then {render leaf t} else {render leaf f})"
  | t => leaf t

/-- 値を戻り値の型の式にする -/
def retExpr (w : Nat) (v : SVal) : String :=
  match v with
  | .bv _ e _ => e
  | .b1 e _ => s!"(if {e} then 1#1 else 0#1)"
  | _ => s!"0#{w}"

/-- 値の poison の条件 -/
def poisonOf (v : SVal) : String :=
  match v with
  | .bv _ _ p | .b1 _ p => p
  | .opaque _ => "true"
  | _ => "false"

/-- `bad`、`exits`、`code`、`printed`、`ret` の5つの定義を書き出す -/
def Result.defs (r : Result) : String :=
  let binders := " ".intercalate (r.params.map fun (n, w) =>
    if w == 1 then s!"({n} : Bool)" else s!"({n} : BitVec {w})")
  let outBits := 8
  let field := fun (name ty : String) (leaf : Tree → String) =>
    s!"def {name} {binders} : {ty} :=\n  {render leaf r.tree}\n"
  let fBad := field "bad" "Bool" fun t => match t with
    | .ret v ub _ => orE ub (poisonOf v)
    | .exit c ub _ => orE ub (poisonOf c)
    | _ => "true"
  let fExits := field "exits" "Bool" fun t => match t with
    | .exit _ _ _ => "true"
    | _ => "false"
  let fCode := field "code" "BitVec 32" fun t => match t with
    | .exit (.bv 32 e _) _ _ => e
    | _ => "0#32"
  let fPrinted := field "printed" s!"BitVec {outBits}" fun t => match t with
    | .ret _ _ out | .exit _ _ out | .unreach out => s!"{r.outId out}#{outBits}"
    | _ => s!"0#{outBits}"
  let fRet := field "ret" s!"BitVec {r.retW}" fun t => match t with
    | .ret v _ _ => retExpr r.retW v
    | _ => s!"0#{r.retW}"
  "\n".intercalate [fBad, fExits, fCode, fPrinted, fRet]

end CmVerify.Llvm.Translate
