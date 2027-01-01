import CmVerify.Spec.Int
import CmVerify.Witness

/-!
# 利用者が付けた名前の意味論

利用者の宣言に使える名前と、利用者が定義した関数の呼び出しの結果を定める。

根拠にした文書は次のとおりである。

- `docs/design/CANONICAL_SPEC.md` の「識別子の予約」
  - 「`__`（連続する2つのアンダースコア）を含む識別子はコンパイラ予約であり、ユーザ宣言（struct/enum/interface/typedef/関数/メソッド/変数/定数/フィールド/enumメンバ/引数/宣言子）には使用できない（構文エラー）。」
  - 例の `int _helper() { ... }` には「単一アンダースコアは自由」の注釈がある
  - 例外は、`extern` の宣言と `use`（FFI）のブロックの中の宣言、組み込みのキーワードとプリプロセッサのシンボルの参照、既にある識別子の参照である
- `docs/design/CANONICAL_SPEC.md` の1節
  - 関数の定義の正しい例として、`void print(string message) { println(message); }` を挙げている（組み込みと同じ名前の関数を定義できる）
- `docs/design/CANONICAL_SPEC.md` の3.0節
  - 「extern宣言…や `use` のFFI宣言と同名の関数を本体付きで定義する併記も、宣言の順序に関わらずコンパイルエラーになる」
  - 「自由関数のオーバーロードは実装されていない。」（1つの名前の関数は、1つだけである）
- `docs/architecture/codegen-native/linking-and-runtime.md` の「Cmのシンボルのローカル化」
  - nativeでは、定義済みの関数とグローバル変数を内部リンケージへ変えるので、Cライブラリと同じ名前の関数を定義しても、ランタイムとCライブラリの参照を横取りしない

規則は次のとおりである。

1. `__` を含む名前は予約されていて、利用者の宣言に書くとコンパイルエラーになる
2. 外部の関数の宣言に書く名前は、予約の検査の対象にならない
3. 外部の関数の宣言と同じ名前の関数を、本体つきで定義すると、コンパイルエラーになる
4. 予約されていない名前の関数の呼び出しは、名前が完全に一致する利用者の関数の本体を、呼び出し1回につき1回実行する（組み込み、Cライブラリ、ランタイム、コンパイラが生成した名前と同じでも変わらない）

仕様に明記が無く、次のように決めた（人が確認する点）。

- 組み込みと同じ名前の関数を定義したときに、利用者の定義が優先されることを、直接に書いた文は無い
  - 予約が `__` を含む名前に限られていることと、1節の例が `print` の定義であることから、利用者の定義が呼ばれるとした
- 予約されていない名前を、変数、フィールド、型などに付けたときも、同じ理由で、宣言のとおりに動くとした
- 予約の一覧の「引数」にはラムダの仮引数を、「変数」には `match` の束縛を、「フィールド」にはペイロードのフィールドを含むとした
-/

namespace CmVerify.Spec.Names

/-- 予約された名前かどうか（規則1。`__` を含む） -/
def reserved (name : String) : Bool := (name.splitOn "__").length > 1

/-- 名前を書く宣言の種類（「識別子の予約」の一覧と、対象外の外部の宣言） -/
inductive Site where
  | struct | enum | interface | typedef | function | method
  | variable | constant | field | member | param | declarator
  /-- 外部の関数の宣言（`extern` と `use` のブロック） -/
  | external
  deriving Repr, DecidableEq, BEq

/-- 予約の検査の対象になる宣言かどうか（規則2） -/
def Site.checked : Site → Bool
  | .external => false
  | _ => true

/-- 宣言の結果 -/
inductive Declared where
  | accepted
  /-- コンパイルエラーになる（診断に含まれる文字列） -/
  | rejected (diag : String)
  deriving Repr, DecidableEq, BEq

/-- 予約された名前を宣言したときの診断（「識別子の予約」の例に書かれた文面） -/
def reservedDiag : String := "Identifiers containing '__' are reserved for the compiler"

/-- 外部の関数と同じ名前の関数を定義したときの診断（`docs/tutorials/ja/advanced/ffi.md` に書かれた文面の先頭） -/
def externalDiag (name : String) : String :=
  s!"function '{name}' is defined with a body but is also declared as an external function"

/-- 名前 `name` を、種類 `site` の宣言に書いた結果（規則1と規則2） -/
def declare (site : Site) (name : String) : Declared :=
  if site.checked && reserved name then .rejected reservedDiag else .accepted

/-- 外部の関数の宣言 `externals` があるプログラムで、名前 `name` の関数を本体つきで定義した結果（規則1と規則3） -/
def define (externals : List String) (name : String) : Declared :=
  if reserved name then .rejected reservedDiag
  else if externals.contains name then .rejected (externalDiag name)
  else .accepted

/-- 利用者が定義した関数（名前と、実引数から戻り値を求める本体） -/
structure Fn (α β : Type) where
  name : String
  body : α → β

/-- 名前 `name` の関数を呼んだ値（規則4。名前が完全に一致する関数が無ければ、値を持たない） -/
def call (fns : List (Fn α β)) (name : String) (arg : α) : Option β :=
  (fns.find? (·.name == name)).map (·.body arg)

/-- 名前 `name` の関数を、実引数の並びの順に1回ずつ呼んだ、戻り値の並びと、本体が実行された回数（規則4） -/
def calls (fns : List (Fn α β)) (name : String) (args : List α) : Option (List β × Nat) :=
  (args.mapM (call fns name)).map fun vals => (vals, vals.length)

/-- 呼び出しの値は、関数の名前によらない（定義と呼び出しの名前を同時に変えても、同じ値になる） -/
theorem call_rename (f : α → β) (a b : String) (x : α) :
    call [⟨a, f⟩] a x = call [⟨b, f⟩] b x := by
  simp [call]

/-- 名前の違う関数が前にあっても、呼び出しの値は変わらない（名前の先頭が同じでも、別の関数は呼ばれない） -/
theorem call_skip (g : Fn α β) (fns : List (Fn α β)) (name : String) (x : α)
    (h : (g.name == name) = false) : call (g :: fns) name x = call fns name x := by
  simp [call, List.find?, h]

witness call_skip (⟨"g", id⟩ : Fn Nat Nat) [] "f" 1 rfl

/-- 検査に使う名前の種類 -/
inductive Kind where
  /-- 組み込みの関数（言語の組み込みと、標準ライブラリの関数） -/
  | builtin
  /-- Cライブラリの関数と変数 -/
  | libc
  /-- Cライブラリの数学の関数 -/
  | math
  /-- ランタイムの関数（`cm_` で始まる名前） -/
  | runtime
  /-- コンパイラが生成する名前と、それに似た名前 -/
  | generated
  /-- リンカとCランタイムが使う名前 -/
  | linker
  deriving Repr, DecidableEq, BEq

/-- 利用者の定義のシグネチャと本体（組み込みともCの関数とも区別がつく計算にする） -/
inductive Sig where
  /-- `int f(int a, int b)`。本体は `a * 7 + b * 3 + 1000` -/
  | ints
  /-- `double f(double a)`。本体は `a * 8.0 + 100.0` -/
  | real
  /-- `double f(double a, double b)`。本体は `a * 8.0 + b * 4.0 + 100.0` -/
  | reals
  deriving Repr, DecidableEq, BEq

/-- 本体の値（`real` と `reals` の実引数は、`0.25` を単位にした整数で表す。結果は必ず整数になる） -/
def Sig.eval : Sig → List Int → Int
  | .ints, [a, b] => a * 7 + b * 3 + 1000
  | .real, [a] => a * 2 + 100
  | .reals, [a, b] => a * 2 + b + 100
  | _, _ => 0

/-- 検査に使う名前（名前、種類、利用者の定義のシグネチャ） -/
structure Entry where
  name : String
  kind : Kind
  sig : Sig := .ints
  deriving Repr, BEq

/-- 名前を定義した関数を、実引数の並びの順に呼んだときに出力される行（それぞれの戻り値と、最後に、本体が実行された回数） -/
def Entry.expected (e : Entry) (args : List (List Int)) : List String :=
  match calls [⟨e.name, e.sig.eval⟩] e.name args with
  | some (vals, n) => vals.map toString ++ [toString n]
  | none => []

end CmVerify.Spec.Names
