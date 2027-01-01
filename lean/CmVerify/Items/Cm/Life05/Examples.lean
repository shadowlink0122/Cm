import CmVerify.Item

/-!
# `CM-LIFE-05` の、文書の例

`move` を使う例を、そのまま1つのプログラムにする。
例の中で「エラー」とコメントに書かれている行は、コメントを外して、コンパイルエラーになることを確かめる。
-/

namespace CmVerify.Items.Cm.Life05

/-- 例のプログラム（`parts` は、`import` の後に並べる部分） -/
def program (parts : List String) (imports : List String := []) : String :=
  "\n\n".intercalate (["\n".intercalate (("std::io::println" :: imports).map (s!"import {·};"))] ++ parts) ++ "\n"

/-- 動かす例 -/
def example' (name : String) (parts : List String) (lines : List String) : ExecCase :=
  { name := s!"example_{name}", whole := some (program parts), expect := lines.map (.exact · "例の出力") }

/-- コンパイルエラーになる例 -/
def rejected (name diag : String) (parts : List String) : ExecCase :=
  { name := s!"example_{name}", whole := some (program parts), expect := [], ending := .reject [diag] }

/-- 「moveキーワードの使用」（`docs/tutorials/ja/types/ownership.md`。`extra` は、コメントを外した行） -/
def keyword (extra : String) : String := s!"int main() \{
    // プリミティブ型も移動可能
    int x = 42;
    int y = move x;  // xの所有権がyへ移動

    println(\"\{y}\");     // OK: yが値を所有
{extra}
    return 0;
}"

/-- 「構造体の移動」 -/
def moveBox (extra : String) : String := s!"struct Box \{ int value; }

int main() \{
    Box a = \{value: 10};
    Box b = move a;  // 明示的な移動

    println(\"\{b.value}\"); // OK: bが所有者
{extra}
    return 0;
}"

/-- 「コピー vs 移動」 -/
def copyOrMove (extra : String) : String := s!"int main() \{
    // デフォルトのコピー動作
    int x = 10;
    int y = x;        // コピー（xとy両方が有効）
    println(\"\{x} \{y}\"); // OK: 両方アクセス可能

    // 明示的な移動
    int a = 20;
    int b = move a;   // 移動
    println(\"\{b}\");    // OK
{extra}
    return 0;
}"

/-- 「deferが参照する変数のmove」（`docs/tutorials/ja/basics/control-flow.md`） -/
def deferBlock (extra : String) : List String := ["struct Buf {
    int id;
}", "void consume(Buf b) {
    println(\"consume {b.id}\");
}", s!"int main() \{
    Buf a = Buf \{ id: 1 };
    \{
        defer println(\"defer sees \{a.id}\");
{extra}
        println(\"working\");
    }
    consume(move a);  // OK: deferのブロックを抜けた後なのでmoveできる
    return 0;
}"]

/-- 10.5節の、`defer` が参照する変数の `move` の例（`docs/design/CANONICAL_SPEC.md`） -/
def deferSpec (extra : String) : List String := ["struct R { int id; }", "void sink(R r) { println(\"sink {r.id}\"); }", s!"int main() \{
    R a = \{id: 1};
    R b = \{id: 2};
    \{
        defer println(\"inner defer sees \{b.id}\");
    }
    sink(move b);  // OK: bを参照するdeferのブロックは退出済み
    defer println(\"defer sees \{a.id}\");
{extra}
    return 0;
}"]

/-- 「借用の仕組み」 -/
def borrowed (extra : String) : String := s!"int main() \{
    int x = 100;
    int* px = &x;  // &演算子でxのアドレスを取得 → xは借用中になる

{extra}
    println(\"*px = \{*px}\");  // ポインタ経由でのアクセスはOK
    return 0;
}"

def exampleCases : List ExecCase := [
  example' "keyword" [keyword ""] ["42"],
  example' "struct" [moveBox ""] ["10"],
  example' "copy_or_move" [copyOrMove ""] ["10 10", "20"],
  -- 「型変換を伴うmove初期化」
  example' "convert" [r#"interface Counter {
    void bump();
    int get();
}

struct Tally { int n; }

impl Tally for Counter {
    void bump() { self.n += 100; }
    int get() { return self.n; }
}

int main() {
    Tally t = {n: 1};
    Counter c = move t;    // インターフェース型への変換を伴うmove
    c.bump();
    println("{c.get()}");  // 101

    int i = 7;
    double d = move i;     // 数値型への変換を伴うmove
    println("{d / 2.0}");  // 3.5

    return 0;
}"#] ["101", "3.5"],
  -- 「デストラクタ持ち構造体の暗黙コピー診断」の、`move` を使う例（デストラクタに、破棄を数えるための出力を足した）
  example' "forms" [r#"struct Res {
    int* p;
}

impl Res {
    ~self() { println("drop"); }
}

struct Holder {
    Res r;
}

Res make() {
    Res r;
    return move r;    // OK: 値返しはreturn moveで
}

int main() {
    Res a;
    Res b = move a;   // OK: 所有権移動（aのdtorは走らない）
    Res c;
    Holder h;
    h.r = move c;     // OK: move代入
    println("assigned");
    Res d = make();
    println("end");
    return 0;
}"#] ["drop", "assigned", "end", "drop", "drop", "drop"],
  example' "defer_block" (deferBlock "") ["working", "defer sees 1", "consume 1"],
  example' "defer_spec" (deferSpec "") ["inner defer sees 2", "sink 2", "defer sees 1"]]

def exampleRejects : List ExecCase := [
  rejected "keyword_use" "variable 'x' used after move" [keyword "    println(\"{x}\");  // エラー: xは移動済みで使用不可"],
  rejected "keyword_assign" "Cannot assign to moved variable 'x'" [keyword "    x = 50;  // エラー: 移動した変数への代入不可"],
  rejected "struct_use" "variable 'a' used after move" [moveBox "    println(\"{a.value}\"); // エラー: aは移動済み"],
  rejected "copy_or_move_use" "variable 'a' used after move" [copyOrMove "    println(\"{a}\"); // エラー: aは移動済み"],
  -- 「ループ内moveの制限」（`has_next` と `take` の定義を足した）
  rejected "loop" "Cannot move variable 'msg' declared outside the loop" [r#"int g_left = 2;

bool has_next() {
    g_left--;
    return g_left >= 0;
}

void take(string s) { println(s); }

int main() {
    string msg = "hello";
    while (has_next()) {
        take(move msg);  // エラー: ループ外で宣言された変数のループ内move
    }
    return 0;
}"#],
  -- 「deferが参照する変数のmove」
  rejected "defer" "Cannot move variable 'x' while a registered defer uses it" [r#"struct Res { int id; }

impl Res {
    self(int id) { self.id = id; }
    ~self() { println("D{self.id}"); }
}

void consume(Res r) {
    println("consume {r.id}");
}

int main() {
    Res x(1);
    defer println("defer sees {x.id}");
    consume(move x);  // エラー: 登録済みのdeferが参照している変数のmove
    return 0;
}"#],
  rejected "defer_block_move" "Cannot move variable 'a' while a registered defer uses it" (deferBlock "        consume(move a);  // エラー: 登録済みのdeferが参照している変数 'a' はmoveできません"),
  rejected "defer_spec_move" "Cannot move variable 'a' while a registered defer uses it" (deferSpec "    sink(move a);  // エラー: Cannot move variable 'a' while a registered defer uses it"),
  rejected "borrow_move" "Cannot move 'x' while it is borrowed" [borrowed "    int y = move x;  // コンパイルエラー: 借用中は移動不可"],
  -- `docs/tutorials/ja/advanced/lambda.md` の、捕まえた変数の `move`
  rejected "capture" "Cannot move captured variable 'n' inside a closure" [r#"int main() {
    int n = 3;
    const int*() f = () => {
        int m = move n;  // エラー: Cannot move captured variable 'n' inside a closure
        return m;
    };
    println("{f()}");
    return 0;
}"#]]

end CmVerify.Items.Cm.Life05
