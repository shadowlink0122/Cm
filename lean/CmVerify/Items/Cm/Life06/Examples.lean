import CmVerify.Item

/-!
# `CM-LIFE-06` の、チュートリアルの例

`docs/tutorials/ja/` の例のうち、デストラクタの出力の順を書いているものを、そのまま1つのプログラムにする。
期待する行は、例のコメントと「出力」の欄に書かれているものである。
-/

namespace CmVerify.Items.Cm.Life06

/-- 「値の破棄の順序と時点」の節の例が使う、`Res` と `make` -/
def exampleBase : String := r#"struct Res { int id; }

impl Res {
    self(int id) { self.id = id; }
    ~self() { println("D{self.id}"); }
    int get() { return self.id; }
}

Res make(int id) {
    Res r(id);
    return move r;
}"#

/-- 例のプログラム（`parts` は、`import` の後に並べる部分） -/
def example' (name : String) (parts : List String) (lines : List String) (imports : List String := []) : ExecCase :=
  { name
    whole := some ("\n\n".intercalate (["\n".intercalate (("std::io::println" :: imports).map (s!"import {·};"))] ++ parts) ++ "\n")
    expect := lines.map (.exact · "例の出力") }

def exampleCases : List ExecCase := [
  -- `docs/tutorials/ja/types/ownership.md` の「move引数のcallee所有」
  example' "example_callee" [r#"struct Res { int id; }

impl Res {
    self(int id) { self.id = id; }
    ~self() { println("D{self.id}"); }
}

void consume(Res r) {
    println("consume {r.id}");
}   // ここでrのデストラクタが実行される

int main() {
    Res x(1);
    consume(move x);   // 所有権はconsumeへ移動
    println("after");  // 出力順: consume 1 → D1 → after
    return 0;
}"#] ["consume 1", "D1", "after"],
  -- `docs/tutorials/ja/types/ownership.md` の「集約の破棄順」
  example' "example_aggregate" [exampleBase, r#"struct Pair {
    Res x;
    Res y;
}

impl Pair {
    ~self() { println("Dpair"); }
}

int main() {
    Res a(1);
    Res b(2);
    Pair p = Pair{x: move a, y: move b};
    Res[2] arr = [Res{id: 3}, Res{id: 4}];
    println("body");
    return 0;
}   // 出力順: body → D4 → D3 → Dpair → D2 → D1"#] ["body", "D4", "D3", "Dpair", "D2", "D1"],
  -- `docs/tutorials/ja/types/ownership.md` の「代入による旧値の破棄」
  example' "example_assign" [exampleBase, r#"int main() {
    Res a(1);
    Res b(2);
    b = move a;           // 旧値（id=2）を破棄してから書き込む
    println("b={b.id}");
    Res c;                // ゼロ値（id=0）
    println("end");
    return 0;
}   // 出力順: D2 → b=1 → end → D0 → D1"#] ["D2", "b=1", "end", "D0", "D1"],
  -- `docs/tutorials/ja/types/ownership.md` の「moveで取り出した場所とmatchの束縛」
  example' "example_move_match" [exampleBase, r#"struct Holder { Res r; }

enum Slot {
    Empty,
    Full(Res)
}

int main() {
    Res a(1);
    Holder h = Holder{r: move a};
    Res got = move h.r;        // h.r にはゼロ値が残る
    println("got {got.id}");

    Res b(2);
    Slot s = Slot::Full(move b);
    match (s) {
        Slot::Full(r) => { println("full {r.id}"); }  // r は s のペイロードを参照するだけ
        Slot::Empty => { println("empty"); }
    }
    println("after match");
    return 0;
}   // 出力順: got 1 → full 2 → after match → D2 → D1 → D0"#] ["got 1", "full 2", "after match", "D2", "D1", "D0"],
  -- `docs/tutorials/ja/types/ownership.md` の「一時オブジェクトの破棄」
  example' "example_temporary" [exampleBase, r#"int from_return() {
    return make(3).get();
}

int main() {
    println("v={make(1).get()}");  // v=1 → D1
    if (make(2).get() == 2) {      // D2 → cond
        println("cond");
    }
    println("r={from_return()}");  // D3 → r=3
    return 0;
}"#] ["v=1", "D1", "D2", "cond", "D3", "r=3"],
  -- `docs/tutorials/ja/advanced/lambda.md` の「デストラクタを持つ構造体のキャプチャ」
  example' "example_capture" [r#"struct Res {
    int id;
}

impl Res {
    ~self() {
        println("dtor {self.id}");
    }
}

int main() {
    Res r = Res{id: 1};
    const int*() f = () => r.id + 100;   // 警告: implicit copy of 'Res' which has a destructor
    Res* p = &r;
    const int*() g = () => p->id + 100;  // OK: ポインタをキャプチャする
    println("{f()} {g()}");              // 101 101
    println("end");
    return 0;                            // ここで dtor 1 が1回だけ出力される
}"#] ["101 101", "end", "dtor 1"],
  -- `docs/tutorials/ja/types/generics.md` の「ジェネリックコレクションのRAII」
  example' "example_vector" [r#"struct TrackedObject {
    int id;
}

impl TrackedObject {
    ~self() {
        println("~TrackedObject({self.id})");
    }
}

int main() {
    {
        Vector<TrackedObject> objects();  // コンストラクタ呼び出し
        objects.push(TrackedObject { id: 100 });
        objects.push(TrackedObject { id: 200 });
        // スコープ終了時:
        // 1. ~Vector()が呼ばれる
        // 2. 各要素の~TrackedObject()が呼ばれる
    }
    return 0;
}"#] ["~TrackedObject(100)", "~TrackedObject(200)"] ["std::collections::vector::*"]]

end CmVerify.Items.Cm.Life06
