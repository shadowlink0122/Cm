# グローバル宣言のLLVM IR対訳

トップレベルの変数・定数宣言はモジュールスコープのLLVMグローバル（`@名前 = linkage global 型 初期値`）として発行され、linkageは `export` の有無で決まる（非exportは `internal`、exportは外部リンケージ）。
初期化子は評価される時点で2種類に分かれる（v0.18.0。設計は[グローバル変数の初期化子の静的評価](../../../design/v0.18.0/global-static-init.md)を参照）。

- 定数だけで決まる初期化子（リテラル・演算・比較・キャスト・配列と構造体のリテラル・`null`・`&グローバル変数`）
  - MIR loweringが静的な初期値（`MirStaticInit`）へ評価し、IRのinitializerへ直接埋め込む
  - 入口の関数やブートコードの経路に依存せず、プログラムの最初の命令より前に値が揃う
  - ジェネリック構造体の型のグローバル変数は、関数の本体にその型の値が現れなくても、モノモーフィゼーションが特殊化した構造体を生成し、プログラムレベルのDCEがその定義を残す（グローバル変数の型を根に含める）
- 実行時にしか決まらない初期化子（関数呼び出し・スライス・インターフェース値など）
  - グローバル自体はゼロ初期化で定義し、MIR loweringが合成する初期化関数 `cm$global_init` が宣言順に代入する
  - 初期化関数は入口の関数（`main`・UEFIの `efi_main`・`#[test]` 関数）の本体の前で呼ばれ、実行済みの印 `cm$global_init_done` で2回目以降は素通りする

参照サイトは常に `load`/`store` + `@名前`（集約は `getelementptr` 経由）であり、O3では書き換えられないグローバルの読み出しが即値へ畳み込まれてグローバル定義自体が消えることも多い。

### グローバル変数（スカラ）

```cm
int counter = 0;

int bump() {
    counter++;
    return counter;
}
```

O3後のIR（抜粋）:

```llvm
@counter = internal unnamed_addr global i32 0

define i32 @bump() local_unnamed_addr {
entry:
  %static_load = load i32, ptr @counter, align 4
  %add = add i32 %static_load, 1
  store i32 %add, ptr @counter, align 4
  ret i32 %add
}
```

リテラル初期化のスカラグローバルは初期値がそのままinitializerに載り、参照サイトは `load`/`store` + シンボル直接参照になる。
非exportのグローバルは `internal` linkageのためモジュール外から見えず、O3は使用実態に応じて `unnamed_addr` などの属性を追加する。

### exportグローバルとlinkage

```cm
export int shared_counter = 7;
```

O3後のIR:

```llvm
@shared_counter = local_unnamed_addr global i32 7
```

`export` を付けるとlinkage指定なし（外部リンケージ）のグローバルになり、他モジュールから `declare`/参照できるシンボルとしてオブジェクトファイルに公開される。
モジュール間の可視性設計は[可視性と重複排除](../../modules/visibility-and-dedup.md)を参照。

### グローバル定数

```cm
const int LIMIT = 42;

int main() {
    println(LIMIT);
    return 0;
}
```

最適化前IR（抜粋）:

```llvm
@LIMIT = internal constant i32 42
...
  %static_load13 = load i32, ptr @LIMIT, align 4
```

O3後のIR（抜粋）:

```llvm
  tail call void @cm_println_int(i32 42)
```

`const` 付きグローバルはIR上も `constant`（書き込み不可・rodata配置）として発行され、参照は通常のloadになる。
O3では `constant` の初期値が全loadへ定数伝播し、参照が全てモジュール内で完結していればグローバル定義自体が削除されて即値だけが残る。

### 非定数初期化子を持つグローバル

```cm
int base() { return 100; }
int origin = base() + 5;
```

最適化前IR（抜粋）:

```llvm
@origin = internal global i32 0
@"cm$global_init_done" = internal global i8 0

define i32 @main(i32 %0, ptr %1) {
...
bb0:
  call void @"cm$global_init"()
  br label %bb1
...
}

define internal void @"cm$global_init"() {
...
bb0:
  %static_load = load i8, ptr @"cm$global_init_done", align 1
  ...
  switch i8 %load, label %bb1 [
    i8 1, label %bb2
  ]

bb1:
  store i8 1, ptr @"cm$global_init_done", align 1
  %0 = call i32 @base()
  ...
  store i32 %load3, ptr @origin, align 4
  ret void

bb2:
  ret void
}
```

初期化子に関数呼び出しなど実行時評価が必要な式を含む場合、グローバル自体はゼロ初期化で定義され、初期化コードは合成された初期化関数 `cm$global_init` へ宣言順にまとめられる。
初期化関数は入口の関数の本体より前で呼ばれ、先頭で実行済みの印を立ててから初期化子を評価するため、`main` を再び呼んでも初期化子を再評価しない。
C++の静的コンストラクタ（`@llvm.global_ctors`）を使わないのは、OS無しの出力先（UEFI・ベアメタル）ではCのランタイムがコンストラクタを実行しないためである。
UEFI・ベアメタルで入口の関数が無いプログラムに実行時の初期化子があると、初期化関数を呼ぶ場所が無いため、MIR loweringが初期化子の位置でエラーを報告する。
この例をO3でコンパイルすると初期化関数と `base()` のインライン展開と定数伝播で初期化コードごと畳み込まれ、`origin` の参照が `main` に閉じていればグローバル定義も消えて即値105だけが残る。

### グローバル集約（構造体・固定長配列）

```cm
int[4] table = [10, 20, 30, 40];

int pick(int i) {
    return table[i & 3];
}
```

O3後のIR（抜粋）:

```llvm
@table = internal unnamed_addr constant [4 x i32] [i32 10, i32 20, i32 30, i32 40]

define internal i32 @pick(i32 %arg0) local_unnamed_addr #1 {
entry:
  %bitand = and i32 %arg0, 3
  %idx_ext = zext i32 %bitand to i64
  %flat_elem_ptr = getelementptr i32, ptr @table, i64 %idx_ext
  %field_load = load i32, ptr %flat_elem_ptr, align 4
  ret i32 %field_load
}
```

定数だけの配列リテラル・構造体リテラルによるグローバル初期化は、initializerへ直接埋め込まれる（v0.17までは `zeroinitializer` のグローバル + `main` 先頭での要素・フィールド単位のstoreに展開していた）。
省いた配列の末尾の要素と構造体のフィールドはゼロで埋まり、文字列の要素は長さヘッダ付きの文字列リテラルを指す。
この例の `table` は書き込まれないため、O3が `constant` へ格上げして読み出し専用のデータに置く。
要素アクセスのIRパターンは[スライスと配列のコード生成](../../codegen-native/slice-and-array-codegen.md)を参照。

### アドレスとキャストの初期値

```cm
struct Console {
    ushort* buffer;
    int column;
}

int counter = 0;
int* counter_ptr = &counter;
Console console = Console { buffer: 0xB8000 as ushort*, column: 2 };
```

最適化前IR（抜粋）:

```llvm
@counter = internal global i32 0
@counter_ptr = internal global ptr @counter
@console = internal global %Console { ptr inttoptr (i64 753664 to ptr), i32 2 }
```

別のグローバル変数のアドレス（`&counter`）はシンボルへの参照としてinitializerに載り、リンク時に再配置で解決される。
整数から変換したポインタ（`0xB8000 as ushort*`）は `inttoptr` の定数式になる。
グローバル変数のアドレスを初期値に持つため、コード生成は全グローバルを定義してから初期値を設定する。

## 関連資料

- [変数宣言のIR対訳](var-decl.md)
- [typedefとマクロのIR対訳](typedef-macro.md)
- [MIRからLLVM IRへの変換](../../codegen-native/mir-to-llvm.md)
- [LLVM最適化パイプラインとCM_DUMP_IR](../../codegen-native/llvm-optimization.md)
- [可視性と重複排除](../../modules/visibility-and-dedup.md)
