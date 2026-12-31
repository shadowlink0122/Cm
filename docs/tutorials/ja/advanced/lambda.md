---
title: ラムダ式
parent: Advanced
---

[English](../../en/advanced/lambda.html)

# ラムダ式

**学習目標:** Cm言語のラムダ式（無名関数）の使い方を学びます。  
**所要時間:** 15分  
**難易度:** 🟡 中級

---

## 概要

ラムダ式は関数をその場で定義できる構文です。

---

## 基本構文

```cm
int main() {
    // 基本形: (型付き引数リスト) => { 文... } または (型付き引数リスト) => 式
    int*(int) double_it = (int x) => { return x * 2; };

    // 例: ブロックを省略した式形式（returnを書かない）
    int*(int) triple = (int x) => x * 3;

    println("{double_it(5)}");  // 10
    println("{triple(5)}");     // 15
    return 0;
}
```

---

## 使用例

### 変数への代入

```cm
// 関数ポインタ型 戻り値型*(引数型) の変数に代入する
int*(int) double_it = (int x) => { return x * 2; };
const int result = double_it(5);  // 10
```

### 高階関数への渡し

```cm
int[5] arr = [1, 2, 3, 4, 5];

// map でラムダ式を使用
int[] doubled = arr.map((int x) => x * 2);   // [2, 4, 6, 8, 10]

// filter でラムダ式を使用
int[] evens = arr.filter((int x) => x % 2 == 0);   // [2, 4]

// reduce でラムダ式を使用（初期値0から畳み込み）
int total = arr.reduce((int acc, int x) => acc + x, 0);   // 15
```

---

## 型推論

引数の型は推論されないため、必ず明示します（`(x) => ...` は構文エラー）。
一方、式形式のラムダの戻り値型は式から推論されます：

```cm
// 戻り値型は式 x * 2 から int と推論される
int*(int) double_it = (int x) => x * 2;
```

---

## 複数引数

```cm
int*(int, int) add = (int a, int b) => { return a + b; };

println("{add(3, 4)}");  // 7
```

---

## 戻り値なし

```cm
void*(int) print_it = (int x) => {
    println("Value: {x}");
};

print_it(42);  // "Value: 42"
```

---

## よくある使用パターン

### コールバック

```cm
void process(int*(int) callback, int value) {
    println("{callback(value)}");
}

int main() {
    process((int x) => x + 100, 5);  // 105
    return 0;
}
```

### ソートのカスタム比較

```cm
int[4] a = [3, 1, 4, 2];

// sortByに比較ラムダを渡して降順ソート（sort()は引数なしの昇順専用）
int[] desc = a.sortBy((int x, int y) => y - x);   // [4, 3, 2, 1]
```

---

## クロージャのキャプチャは値コピー（読み取り専用）

ラムダ式が外側の変数を参照すると、その変数は**値としてキャプチャ（コピー）**されます。
コピーへの書き込みは元の変数に反映されないため、キャプチャした変数への代入・複合代入・インクリメント/デクリメントはコンパイルエラーになります（構造体メンバや配列要素への書き込みも同様です）。

```cm
int x = 1;
const void*() f = () => {
    x = 42;  // エラー: Cannot assign to captured variable 'x' inside a closure
};
```

外側の変数を変更したい場合は、ポインタをキャプチャして間接的に書き込みます（ポインタ値のコピーは元の変数を指したままなので変更が伝播します）。

```cm
int x = 1;
int* px = &x;
const void*() f = () => { *px = 42; };  // OK: ポインタ経由の書き込みは伝播する
f();
println("{x}");  // 42
```

### キャプチャになる変数（v0.18.0）

キャプチャになるかどうかは、ラムダ本体でその名前を使った時点で外側の変数を指しているかで決まります。

- 外側の関数のローカル変数や仮引数、グローバル変数を本体で使うと、キャプチャになります
- 文字列補間（`"{x}"`）、`match`、メソッド呼び出しの引数、スライスの範囲指定、ネストしたラムダの中など、本体のどこで使っても同じです
- ラムダ自身の仮引数と、本体の中で宣言したローカル変数は、キャプチャになりません
- キャプチャした値は、クロージャを呼び出すたびに、その時点の外側の変数からコピーされます

```cm
int base = 10;
const int*(int) calc = (int v) => {
    int t = v * 2;            // v と t はラムダ自身の変数（キャプチャではない）
    println("base={base}");  // 文字列補間の中の base もキャプチャされる
    return t + base;
};
println("{calc(3)}");  // base=10 に続けて 16
base = 20;
println("{calc(3)}");  // base=20 に続けて 26（呼び出した時点の値が使われる）
```

同じ関数の中では、ラムダの仮引数や本体のローカル変数に、外側で既に見えている変数と同じ名前を付けることはできません（コンパイルエラー）。

```cm
int x = 1;
const int*(int) f = (int x) => x * 2;  // エラー: Variable 'x' is already declared in an enclosing scope
```

### デストラクタを持つ構造体のキャプチャ（v0.18.0）

デストラクタを持つ構造体を値でキャプチャすると、元の資源を共有する浅いコピーになるため、[暗黙コピー](../types/ownership.html)として警告されます（`cm check --strict` / `cm lint --strict` ではエラー）。

- クロージャは、キャプチャした値のデストラクタを実行しません（デストラクタは、値を所有する外側のスコープの終了時に1回だけ実行されます）
- 警告を避けるには、構造体へのポインタをキャプチャします

```cm
struct Res {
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
}
```

キャプチャした変数をクロージャの中で `move` することもできません（型を問わずコンパイルエラーになります。値の所有者は外側のスコープのままで、クロージャは何度も呼び出せるためです）。

```cm
int n = 3;
const int*() f = () => {
    int m = move n;  // エラー: Cannot move captured variable 'n' inside a closure
    return m;
};
```

---

## キャプチャ付きクロージャの束縛は宣言時に固定

外側の変数をキャプチャするラムダ（キャプチャ付きクロージャ）は、代入先の変数へ**宣言時の初期化でのみ**束縛できます。
クロージャを保持する変数への再代入、および宣言済み変数へのキャプチャ付きクロージャの代入はコンパイルエラーになります（クロージャの束縛は宣言時に固定されるため、再代入を許すと再代入前のクロージャが呼ばれ続ける誤動作になります）。

```cm
int two = 2;
int three = 3;
int*(int) f = (int x) => { return x * two; };  // OK: 宣言初期化での束縛
f = (int x) => { return x * three; };  // エラー: Cannot reassign variable 'f' that holds a capturing closure
```

別のクロージャを使いたい場合は新しい変数を宣言します。
なお、キャプチャしないラムダはただの関数ポインタなので自由に再代入できます。

また、キャプチャ付きクロージャを保持する変数を**別のラムダがキャプチャする**こともできません（クロージャは値としてキャプチャされるとキャプチャ環境を失います）。

```cm
int base = 7;
const int*(int) g = (int x) => { return x + base; };
const int*(int) h = (int x) => { return g(x); };  // エラー: Cannot capture the capturing closure 'g' in another lambda
```

ラムダの中にラムダを書くネストで、内側のラムダだけがキャプチャ付きクロージャを保持する変数（上の例の `g`）を使う場合も、同じエラーになります。
内側のラムダだけが使うのが外側の関数の通常の変数であれば、外側のラムダもその変数を推移的にキャプチャするため、正しく動作します（v0.18.0）。

```cm
int a = 5;
const int*() outer = () => {
    const int*() inner = () => a + 1;  // 内側のラムダだけが a を使う
    return inner();
};
println("{outer()}");  // 6
```

キャプチャ付きクロージャは、次のいずれかの形で使用してください。

- 宣言した変数からの直接呼び出し
- `map`/`filter` 等の組み込み高階メソッドへの直接渡し
- ラムダ式の即時呼び出し（v0.18.0。`((int x) => x + n)(1)` の形）
- 宣言の初期化でコピーした変数からの直接呼び出し（v0.18.0。`auto g = f;` のコピー先も、コピー元と同じクロージャとして扱われます）

```cm
int n = 7;
int v = ((int x) => x + n)(1);  // 即時呼び出し
const int*(int) f = (int x) => x + n;
auto g = f;                     // 宣言の初期化によるコピー
println("{v} {g(1)}");          // 8 8
int[3] arr = [1, 2, 3];
int[] added = arr.map(g);       // [8, 9, 10]
```

キャプチャ付きクロージャを**関数から返す**こともできません（v0.18.0。値として返すとキャプチャ環境が失われるため、型検査エラーで拒否されます）。

```cm
int*(int) make_adder(int n) {
    return (int x) => { return x + n; };  // エラー: Cannot return a capturing closure
}
```

式形式ボディのラムダがキャプチャ付きクロージャを値として返す形（`() => (int x) => x + n`）も、同じエラーになります。
キャプチャしないラムダのreturnは従来どおり可能です。

`return` のほかにも、キャプチャ付きクロージャを値として別の場所へ持ち出す使い方は、キャプチャ環境が失われるため全てコンパイルエラーになります（v0.18.0）。

- 関数、メソッド、コンストラクタ、ジェネリック関数への引数渡し
- 構造体フィールドや配列要素への格納（代入、構造体リテラル、配列リテラル、スライスへの `push`）
- enumのペイロード（`Option` と `Result` を含む）やユニオンへの格納
- 三項演算子や `match` 式の分岐の値にすること（`(c ? f : g)(x)` のように式を経由して呼び出す形も含みます）
- グローバル変数や `static` 変数への束縛
- `as` によるキャスト（`f as void*` や `f as int*(int)`）

クロージャを保持する変数に `&` を付けた形（`&f`）や、`move` で移した変数も同じ規則で扱われるため、これらの経路や `return` で持ち出すことはできません。

```cm
int apply(int*(int) fn, int v) {
    return fn(v);
}

int main() {
    int k = 5;
    bool c = true;
    const int*(int) f = (int x) => x + k;
    const int*(int) g = (int x) => x - k;
    int a = apply(&f, 1);       // エラー: Cannot pass a capturing closure to function parameter 1 of 'apply'
    int b = (c ? f : g)(10);    // エラー: Cannot use a capturing closure as a branch of a conditional or match expression
    void* p = f as void*;       // エラー: Cannot cast a capturing closure to '*void'
    int d = c ? f(10) : g(10);  // OK: 分岐ごとに直接呼び出す
    return 0;
}
```

キャプチャしないラムダはただの関数ポインタなので、引数渡し、構造体フィールドへの格納、`return`、キャストに使えます。

## 文形式ボディのローカル変数（v0.18.0）

文形式のラムダ本体ではローカル変数を宣言して利用できます。
戻り値型は実行順で最初に評価される値付き `return` から推論されます。

```cm
int*(int) f = (int x) => {
    int d = x * 2;
    return d;  // OK: 本体ローカルを返せる
};
```

---

## 次のステップ

- [関数ポインタ](function-pointers.html) - 関数の詳細
- [スライス型](slices.html) - 高階関数の詳細

---

**最終更新:** 2026-12-13

---

<!-- nav -->
← 前: [高度な機能編 - 関数ポインタ](function-pointers.html) ｜ [目次](index.html) ｜ 次: [高度な機能編 - 文字列操作](strings.html) →
