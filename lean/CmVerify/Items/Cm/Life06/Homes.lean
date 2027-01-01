import CmVerify.Items.Cm.Life06.Routes

/-!
# `CM-LIFE-06` の、本体の置き場所ごとの検査

同じ本体（変数、入れ子のブロック、ループ、一時の値、代入、早い `return`、`defer`）を、関数のほかに、メソッド、コンストラクタ、デストラクタ、ラムダなどの本体に置く。
期待する行は、関数の本体として評価したもので、どこに置いても同じになる。
-/

namespace CmVerify.Items.Cm.Life06

open CmVerify.Gen
open CmVerify.Spec.Drop
open CmVerify.Gen.Drop.Types
open CmVerify.Gen.Drop.Forms

/-- 置き場所を変えて確かめる本体（`calls` は、本体の中で関数を呼び出すかどうか。`n` が1なら、途中で抜ける） -/
def homeBody (calls unit : Bool) : List Stmt :=
  let make := fun (n : Int) => if calls then mk n else r n
  let leave := fun (k : Int) => if unit then Stmt.ret else .retNum (.lit k)
  [local' "a" 1, .defer (.say "d1"), .block [.bind "b" res (make 2), .say "in"],
    .forLoop (.num "i" (.lit 0)) (.less (.var "i") 2) (.addNum "i" (.lit 1)) [.bind "c" res (.literal res 0 (.plus (.var "i") 10)), .branch (.same (.var "i") 0) [.cont] none, .tell "i" (.var "i")]] ++
  (if calls then [.num "k" (.first (mk 3)), .tell "k" (.var "k")] else []) ++
  [.set (at' "a") (make 4), .branch (is 1) [.say "early", leave 1] none, .bind "e" owner (.literal owner 0 (.lit 5)), .defer (.say "d2"), .say "last", leave 0]

/-- 本体の置き場所 -/
structure Home where
  name : String
  /-- 本体の行（字下げ済み）から作る宣言 -/
  decls : List String → List String
  /-- 検査の本体の先頭に足す文 -/
  setup : List String := []
  /-- 関数の呼び出し `f(k)` の代わりに書く式（`unit` なら、文） -/
  call : Int → String
  /-- 値を返さない置き場所かどうか -/
  unit : Bool := false
  /-- 本体の中で関数を呼び出せるかどうか -/
  calls : Bool := true

def wrap (head : String) (lines : List String) : String := "\n".intercalate ([head ++ " {"] ++ lines ++ ["}"])

/-- `impl` の中の1つのメソッド -/
def inImpl (head method : String) (lines : List String) : String := "\n".intercalate ([head ++ " {", s!"    {method} \{"] ++ Gen.Drop.indent lines ++ ["    }", "}"])

def homes : List Home := [
  { name := "method", decls := fun ls => ["struct HomeM { int k; }", inImpl "impl HomeM" "int work(int n)" ls], setup := ["HomeM h = HomeM{k: 0};"], call := fun k => s!"h.work({k})" },
  { name := "static", decls := fun ls => ["struct HomeS { int k; }", inImpl "impl HomeS" "static int work(int n)" ls], call := fun k => s!"HomeS::work({k})" },
  { name := "constructor", decls := fun ls => ["struct HomeC { int k; }", inImpl "impl HomeC" "self(int n)" ("    self.k = n;" :: ls)], call := fun k => s!"\{ HomeC h({k}); }", unit := true },
  { name := "destructor", decls := fun ls => ["struct HomeD { int k; }", inImpl "impl HomeD" "~self()" ("    int n = self.k;" :: ls)], call := fun k => s!"\{ HomeD h = HomeD\{k: {k}}; }", unit := true },
  { name := "implement", decls := fun ls => ["interface Worker { int run(int n); }", "struct HomeI { int k; }", inImpl "impl HomeI for Worker" "int run(int n)" ls], setup := ["HomeI h = HomeI{k: 0};"], call := fun k => s!"h.run({k})" },
  { name := "dynamic", decls := fun ls => ["interface Mover { int go(int n); }", "struct HomeV { int k; }", inImpl "impl HomeV for Mover" "int go(int n)" ls], setup := ["HomeV h = HomeV{k: 0};", "Mover w = h;"], call := fun k => s!"w.go({k})" },
  { name := "generic", decls := fun ls => [wrap "<T> int home_generic_of(T v, int n)" ls], call := fun k => s!"home_generic_of(true, {k})" },
  { name := "cell", decls := fun ls => ["struct HomeG<T> { T v; }", inImpl "impl<T> HomeG<T>" "int work(int n)" ls], setup := ["HomeG<bool> h = HomeG<bool>{v: true};"], call := fun k => s!"h.work({k})" },
  { name := "primitive", decls := fun ls => ["interface Counter { int count(int n); }", inImpl "impl int for Counter" "int count(int n)" ls], setup := ["int h = 5;"], call := fun k => s!"h.count({k})" },
  { name := "lambda", decls := fun _ => [], call := fun k => s!"h({k})", calls := false }]

/-- 本体を置き場所へ移した検査 -/
def homeCase (name : String) (h : Home) (body : List Stmt) (calls : List Int := [0, 1]) : ExecCase :=
  let head := if h.unit then s!"void {name}(int n) \{" else s!"int {name}(int n) \{"
  let c := (solo name body calls (if h.unit then .unit else .num)).toCase
  match c.decls.partition (·.startsWith head) with
  | ([own], rest) =>
    let lines := ((own.splitOn "\n").drop 1).dropLast
    let setup := if h.name == "lambda" then ["const int*(int) h = (int n) => {"] ++ lines ++ ["};"] else h.setup
    let swap := fun (s : String) => calls.foldl (init := s) fun s k => if h.unit then s.replace s!"{name}({k});" (h.call k) else s.replace s!"{name}({k})" (h.call k)
    { c with decls := rest ++ h.decls lines, body := setup ++ c.body.map swap }
  | _ => { c with expect := [] }

def homeCases : List ExecCase := homes.map fun h => homeCase s!"home_{h.name}" h (homeBody h.calls h.unit)

/-! ## 自分のフィールドの取り出しと代入 -/

/-- メソッドとデストラクタの中で、`self` のフィールドを取り出すか、代入する検査 -/
def memberCases : List ExecCase := [
  -- 取り出したフィールドには、ゼロ値が残る
  raw "member_take" ["struct Desk { int id; Res r; }", "impl Desk {\n    ~self() { println(\"K{self.id}\"); }\n    Res give() { return move self.r; }\n}"]
    ["Desk h = Desk{id: 1, r: Res{id: 2}};", "Res a = h.give();", "println(\"a{a.id}\");", "println(\"last\");"] ["a2", "last", "D2", "K1", "D0"],
  raw "member_put" ["struct Shelf { int id; Res r; }", "impl Shelf {\n    ~self() { println(\"L{self.id}\"); }\n    void put(Res v) { self.r = move v; println(\"put\"); }\n    void renew(int n) { self.r = make_Res(n); println(\"renew\"); }\n}"]
    ["Shelf h = Shelf{id: 1, r: Res{id: 2}};", "h.put(Res{id: 3});", "h.renew(4);", "println(\"last\");"] ["D2", "put", "D3", "renew", "last", "L1", "D4"],
  -- デストラクタの本体で取り出した値と、代入した値（フィールドは、本体の後に破棄する）
  raw "member_take_in_destructor" ["struct Tray { int id; Res r; }", "impl Tray { ~self() { println(\"Y{self.id}\"); Res t = move self.r; println(\"t{t.id}\"); } }"]
    ["{", "    Tray h = Tray{id: 1, r: Res{id: 2}};", "    println(\"in\");", "}", "println(\"last\");"] ["in", "Y1", "t2", "D2", "D0", "last"],
  raw "member_put_in_destructor" ["struct Case { int id; Res r; }", "impl Case { ~self() { println(\"E{self.id}\"); self.r = make_Res(9); println(\"r{self.r.id}\"); } }"]
    ["{", "    Case h = Case{id: 1, r: Res{id: 2}};", "    println(\"in\");", "}", "println(\"last\");"] ["in", "E1", "D2", "r9", "D9", "last"]]

#guard homeCases.all (!·.expect.isEmpty)

end CmVerify.Items.Cm.Life06
