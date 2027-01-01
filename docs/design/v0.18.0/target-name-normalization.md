# コンパイルターゲットの名前の正規化（#807・#828）

## 背景

### 観測

- `//! platform:` ディレクティブ（#807）
  - `--target` に書けるベアメタルの名前（`baremetal-arm`・`bm`・`baremetal-x86`・`bm-x86`）と、`//! platform:` に書ける名前（`baremetal`・`bm`）が噛み合わず、`--target=baremetal-x86`・`--target=bm-x86`・`--target=baremetal-arm` で通る値が1つも無かった
  - `//! platform: baremetal-x86` と `--target=baremetal-x86` の組み合わせはv0.15.0では受理されていた（回帰）
  - 不一致のヒントは、存在しない `--target=baremetal` を案内していた
- `#[target(...)]` 属性（#828）
  - `cm compile --target=bm-x86` と `cm compile --target=ts` では、現在のターゲットが `native` とみなされ、`#[target(native)]` の宣言が選ばれていた
  - `cm run --target=js`（`ts`・`web` も同じ）は、プログラムをJavaScriptへ変換してNode.jsで実行するのに、`native` 版の宣言を選んでいた
  - `#[target(ts)]` と `#[target("bm-x86")]` は、未知のターゲット名として警告されていた
- `cm test` のバックエンドの振り分け（`//! platform:` の判定と同じブロックにあった既存の不具合）
  - `//! platform: !js|sv`（`js`・`ts`・`sv` 以外）のファイルをSVのフローへ送り、`this file targets platform '!js|sv' (current: sv)` で失敗していた

### 原因

1. ターゲットの名前の解釈が次の場所に別々に書かれ、それぞれが知っている名前が違っていた
   - `//! platform:` の有効な名前の表 `kValidPlatforms`（`src/cmd/cm/build.cpp`、v0.17.0で追加）
   - `//! platform:` の値と `--target` の文字列の比較 `match_platform_directive`（`src/cmd/cm/util.cpp`、同一視するのは `ts` と `js` だけ）
   - `#[target(...)]` の判定に使う `string_to_target`（`src/internal/base/target.hpp`、`bm-x86`・`ts`・`baremetal` を知らず `native` を返す）
   - 型検査が警告に使う既知の名前の表（`src/internal/types/checking/decl/attributes.cpp`）
   - コード生成と条件付きコンパイルの定数の振り分け（`src/cmd/cm/backend/llvm.cpp`・`src/internal/module/graph.cpp`、ここだけは全ての別名を知っていた）
2. `#[target(...)]` の絞り込みは、`cm run` のときだけ `--target` に関係なく `native` に固定されていた（`cm run` がJITだけで実行していた頃の前提が残っていた）
3. `cm test` のSVのフローへの振り分けは、`//! platform:` の値を `|` で区切って `sv`・`verilog`・`systemverilog` の綴りを探すだけで、先頭の `!` を見ていなかった

### 期待

- `--target` に書ける綴りは、`//! platform:` と `#[target(...)]` にもそのまま書けるのが正しい
- 同じターゲットの別名どうし（`bm` と `baremetal-arm`、`bm-x86` と `baremetal-x86`）は、どこでも同じターゲットとして扱うのが正しい
- `cm run` も含めて、`#[target(...)]` は実際に生成して実行するコードの出力先で絞り込むのが正しい
  - #828 の期待どおり、`cm run --target=js`（`ts`・`web`）は、`cm compile --target=js` と同じ宣言を選んで同じ結果になるのが正しい
- 診断の一覧とヒントは、実在する名前だけを案内するのが望ましい
- `cm test` は、否定形のディレクティブを否定形として読み、`native` を許すファイルをJITで実行するのが正しい

## 構文例と出力例

### `//! platform:` と `#[target(...)]` に `--target` の綴りを書く

`--target` に書ける綴り（`baremetal-x86` と、その短縮形の `bm-x86` など）を、`//! platform:` と `#[target(...)]` にそのまま書ける。
`#[target(...)]` では、ハイフンを含む名前を文字列で書く。

```cm
//! platform: baremetal-x86

#[target(native)]
int pick() {
    println("native");
    return 1;
}

#[target("bm-x86")]
int pick() {
    return 2;
}

int main() {
    return pick();
}
```

```bash
cm compile --target=bm-x86 kernel.cm -o kernel.o
cm compile --target=baremetal-arm kernel.cm -o kernel.o
```

- `--target=bm-x86` は `--target=baremetal-x86` と同じターゲットとして `//! platform:` に一致し、`#[target("bm-x86")]` の `pick` を選ぶ
  - 修正前は `error: unknown platform 'baremetal-x86' in //! platform: directive` で止まっていた
- `--target=baremetal-arm` はディレクティブに一致しないので、ビルドできる `--target` の値を案内して止まる

```
error: this file targets platform 'baremetal-x86' (current: baremetal-arm)
  file: kernel.cm
hint: this file can be built with --target=baremetal-x86
```

### `#[target(ts)]` で TypeScript の出力の宣言を選ぶ

```cm
#[target(native)]
string which() {
    return "native";
}

#[target(ts)]
string which() {
    return "ts";
}

int main() {
    println(which());
    return 0;
}
```

| コマンド | 出力 |
|---|---|
| `cm run which.cm` | `native` |
| `cm run --target=ts which.cm` | `ts`（JavaScriptへ変換してNode.jsで実行する） |
| `cm compile --target=ts which.cm -o which.ts` | `"ts"` を返す `which` だけを出力する |

- 修正前は `ts` を未知の名前として警告したうえで `native` とみなしたので、2つの `which` が重複定義のエラーになっていた

### `cm run` で実行できない `--target`

`cm run` は `--target=wasm` と `--target=sv` のプログラムを実行できない。
プログラムの中身によらず、ソースを処理する前に次の案内を出して終了コード `1` で終わる（`cm test` のJITフローも同じ）。

```
error: cm run does not support direct execution of --target=wasm
hint: run 'cm compile --emit-llvm --target=wasm -o out.wasm' and execute it with wasmtime out.wasm etc.
```

### `cm test` の振り分け

`cm test` は、`sv`（`verilog`・`systemverilog`）を列挙した否定形でないディレクティブのファイルだけをSVのシミュレーションで実行する。
否定形の `//! platform: !js|sv` は `js`・`ts`・`sv` 以外を表すので、`#[test]` 関数をホストのJITで実行する。

```cm
//! platform: !js|sv
import std::debug::assert;

#[test]
void adds() {
    assert(1 + 1 == 2, "1 + 1 == 2");
}

int main() {
    return 0;
}
```

`cm test adds.cm` の出力は次のとおり（修正前はSVのフローへ送られ、`this file targets platform '!js|sv' (current: sv)` で失敗していた）。

```
[PASS] adds
✓ 1 test(s) passed
```

## 方針

### 名前の表を1つにする

`src/internal/base/target/name.hpp` の `kTargetNames` を名前の唯一の定義にする。
各行は「`--target` に書いたときに選ぶターゲット」と「`//! platform:` と `#[target(...)]` に書いたときに一致するターゲットの集合」を持つ。

| 名前 | `--target` に書いたとき | `//! platform:` と `#[target(...)]` に書いたとき |
|---|---|---|
| `native` | `native` | `native` |
| `jit` | 書けない | `native` |
| `wasm` | `wasm` | `wasm` |
| `js` | `js` | `js`・`ts` |
| `ts` | `ts` | `js`・`ts` |
| `web` | `web` | `web` |
| `sv`・`verilog`・`systemverilog` | `sv` | `sv` |
| `uefi` | `uefi` | `uefi` |
| `baremetal` | 書けない | `baremetal-arm`・`baremetal-x86` |
| `baremetal-arm` | `baremetal-arm` | `baremetal-arm` |
| `bm` | `baremetal-arm` | `baremetal-arm`・`baremetal-x86` |
| `baremetal-x86`・`bm-x86` | `baremetal-x86` | `baremetal-x86` |

- ターゲットの列挙 `Target` は、ARMとx86のベアメタルを別の値にし、`TS` を加えた
- `--target` に書ける名前を条件に書くと、少なくともそのターゲットに一致する（表の不変条件として単体テストで検証する）
- 次の利用側は、文字列を直接比べずにこの表で正規化する
  - `//! platform:` の検査と `#[target(...)]` の絞り込み（`src/cmd/cm/build.cpp`）
  - `cm run` の実行方法の振り分け（`src/cmd/cm/backend/run.cpp`）
  - LLVMのコード生成ターゲットの振り分け（`src/cmd/cm/backend/llvm.cpp`）
  - 条件付きコンパイルの `__BAREMETAL__` などの定義（`src/internal/module/graph.cpp`）
  - `#[target(...)]` の未知の名前の警告（`src/internal/types/checking/decl/attributes.cpp`）
  - ポインタ幅の決定（`set_target_pointer_size`）
- `cm test` のSVのフローへの振り分け（`//! platform:` の値で決める）も、この表で判定する（後述の「`cm test` のバックエンドの振り分け」）
- `--target` によるJavaScript系とSV系の出力先の振り分け（`src/cmd/cm/build.cpp` の `opts.target == "js"` などの比較）は、この変更では書き換えない
  - 全ての綴りを並べていて、綴りの漏れは無い
  - 新しく `--target` で振り分ける箇所は、文字列を比べずにこの表を使う

### 2つの条件の判定

判定は `src/internal/base/target/condition.hpp` にまとめ、2つの書き方の違いはこのファイルにだけ置く。

- `//! platform:` は、現在のターゲットが名前の集合に含まれるかで判定する
  - ARMとx86のベアメタルを区別する（`//! platform: baremetal-x86` は `--target=baremetal-arm` に一致しない）
  - `js` と `ts` は互いに一致し、`web` には一致しない（従来の判定と同じ）
  - 否定形（`!js|sv`）も同じ集合で判定するので、`!js` は `ts` も除く
- `#[target(...)]` は、同じ名前の表を使い、従来の仕様の2つの規則を保つ
  - `js` と `ts` は `web` にも一致する（JavaScriptを出力する全てのターゲット）
  - ベアメタルの名前はARMとx86を区別しない（区別するかどうかは #874 で扱う）
  - 未知の名前は従来どおり `native` とみなし、型検査が未知の名前として警告する

### 現在のターゲットの決め方

`//! platform:` の検査と `#[target(...)]` の絞り込みは、どちらも名前の表で正規化したターゲットで判定するが、何を現在のターゲットとするかは次のように分ける（`src/cmd/cm/util.cpp`）。

- `//! platform:` は、利用者が指定した出力先で判定する（`resolve_platform_target`。コマンドによらない）
  1. `--target` があれば、名前の表で正規化する
  2. `--target` が無く `--emit-js` があれば `js` とする
  3. それ以外は `native` とする
- `#[target(...)]` は、実際に生成して実行するコードの出力先で絞り込む（`resolve_filter_target`）
  - `cm compile` は `//! platform:` と同じターゲットを使う
  - `cm run` と `cm test` のJIT実行は、`run_execution_target` が決める実行先を使う
  - 名前の表に無い `--target` は、従来どおり `native` として絞り込む（`cm compile` はコード生成の段で未知のターゲットとして診断する）

`run_execution_target` は、`cm run` の実行方法の振り分け（`src/cmd/cm/backend/run.cpp`）と、実行できない `--target` の拒否（`reject_unrunnable_target`）も使う。
絞り込みと実行方法を同じ関数で決めるので、選んだ宣言と実行先が食い違わない。

| `cm run` の `--target` | 実行方法 | 絞り込みのターゲット |
|---|---|---|
| 無し・`native` | ホストのJIT | `native` |
| `js`・`ts`・`web` | JavaScriptへ変換してNode.jsで実行（型注釈もHTMLも作らない） | `js` |
| `uefi`・`baremetal-arm`・`bm`・`baremetal-x86`・`bm-x86` | ホストのJIT（#809） | `native` |
| `wasm`・`sv`（`verilog`・`systemverilog` を含む） | 実行できないので、ソースを処理する前に拒否する | 無し（絞り込みまで進まない） |
| 名前の表に無い名前 | ホストのJIT（#809） | `native` |

- `cm run` は `--emit-js` を見ずに `--target` だけで実行方法を決めるので、`cm run --emit-js` も `native` として絞り込む
- `cm test` のJITフロー（`cm run` と同じ経路）も、この表のとおりに扱う

#### `cm run --target=wasm` と `sv` をソースを処理する前に拒否する理由

- 修正前の `cm run` は、`--target` によらず `native` として宣言を絞り込み、型検査とMIRへの変換を終えた後で `wasm` と `sv` の実行を拒否していた
- 拒否の前に絞り込みと型検査を行うと、どの宣言が残るかによって、拒否の案内の代わりに本題と関係の無いエラーが出る
  - `native` として絞り込むと、`#[target(wasm)]` の版にだけ `main` があるプログラムは「`main` が見つからない」エラーになる
  - `wasm` や `sv` として絞り込むと、`native` の版に頼るプログラムは型エラーや「`main` が見つからない」エラーになる
- どちらで絞り込んでも利用者が拒否の案内を見られない組み合わせが残るので、拒否を絞り込みより前に移した
  - `build.cpp` は、入力ファイルを読み込んだ後、`//! platform:` の検査とフロントエンドより前に `reject_unrunnable_target` を呼ぶ
  - `cm test` のJITフローも拒否するため、呼ぶ位置は `cm test` の振り分け（JITフローを `cm run` と同じ経路に切り替える処理）の後にする
  - 入力ファイルの指定が無いときと、ファイルを開けないときのエラーは、従来どおり拒否より先に出る
- 拒否の案内は修正前と同じメッセージ（`wasm` は `cm compile --emit-llvm --target=wasm` を、`sv` は `cm test` を案内する）を使う

#### `cm test` のバックエンドの振り分け

- `cm test` は、`//! platform:` の値でSVのシミュレーションとホストのJITのどちらで `#[test]` 関数を実行するかを決める
- 修正前は値を `|` で区切って `sv`・`verilog`・`systemverilog` の綴りを探し、先頭の `!` を見ていなかった
  - そのため、`!js|sv`（`js`・`ts`・`sv` 以外）のように2つ目以降に `sv` を書いた否定形のファイルをSVのフローへ送り、`this file targets platform '!js|sv' (current: sv)` の不一致で失敗していた
- 名前の表で判定する `platform_directive_lists`（`src/internal/base/target/condition.hpp`）で、SVの名前を列挙した否定形でないディレクティブだけをSVのフローにする
  - 否定形のディレクティブは、`native` を許すかどうかでJITのフローとして判定する（`!js|sv` は通り、`!native|sv` は「JITでは実行できない」エラーになる）

#### `cm run --target=web` を `js` として絞り込む理由

- #828 の本文は、`cm run --target=js`（`ts`、`web`）について「JavaScriptへ変換してnodeで実行するので、`cm compile --target=js` と同じ宣言を選び、同じ結果になるのが正しい」と期待している
- `cm run --target=web` はHTMLを作らずにNode.jsで実行するので、実行環境は `cm run --target=js` と同じである
- `#[target(web)]` の宣言はブラウザ向け（DOMなど、Node.jsに無いAPIを使う）なので、Node.jsで実行するときに選ぶと動かない
- `#[target(js)]` と `#[target(!web)]` を重ねたNode.js向けの宣言は、`js` として絞り込めば選ばれる

#### `cm run --target=uefi` とベアメタルの名前を `native` として絞り込む理由

- `cm run` は、これらのターゲットでもプログラムをホストのJITで実行する（#809 で扱う）
- UEFIやベアメタル向けの宣言（ホストに無い関数を呼ぶものなど）を選ぶと、JITのリンクで失敗する
  - 例えば `#[target(native)]` と `#[target(uefi)]` の版を持ち、`uefi` 版だけが `extern "C"` の関数を呼ぶプログラムは、修正前は `native` 版を実行して成功していたが、`uefi` 版を選ぶと `JIT session error: Symbols not found` で失敗する
- 修正前と同じ宣言を選ぶので、修正前に動いていたプログラムの結果は変わらない
- ただし `#ifdef __UEFI__` と `#ifdef __BAREMETAL__` は `--target` に従うので、`cm run --target=uefi` では `#ifdef` と `#[target(...)]` の判定が食い違う
  - 例えば `#ifdef __UEFI__` の側の分岐と、`#[target(native)]` の版の宣言が同時に選ばれる
  - この食い違いは修正前と同じで、#809 で実行を拒否すれば解消する
- #809 で実行方法を直すとき（実行できないことを知らせて拒否するか、QEMUなどで実行するか）に、`run_execution_target` の対応を合わせて変える

#### `//! platform:` は指定した出力先で判定する理由

- `//! platform:` は、そのファイルをビルドできる `--target` の宣言である
- `cm run --target=uefi` に `//! platform: uefi` のファイルを渡したときに、実行先の `native` で判定すると「現在: `native`」の不一致になり、利用者が指定した `--target` と食い違う診断になる
- 従来の判定もコマンドによらず `--target`（無ければ `--emit-js`）で決めていたので、この変更で変えるのは名前の解釈だけにした

### 診断

- `//! platform:` の不明な値のエラーと、`#[target(...)]` の未知の名前の警告は、書ける名前の一覧を表から作る
- `//! platform:` の不一致のヒントは、ディレクティブの値をそのまま `--target=` へ入れるのをやめ、そのファイルをビルドできる実在の `--target` の値を並べる

```
error: this file targets platform 'baremetal' (current: uefi)
  file: kernel.cm
hint: this file can be built with --target=baremetal-arm, --target=baremetal-x86
```

- `//! platform:` を書いたファイルでは、名前の表に無い `--target`（`baremetal`、`jit` など）を、不一致より先に未知のターゲットのエラーにする
  - メッセージは `cm compile` のコード生成の段と同じもの（`CliUnknownTarget` と有効なターゲットの一覧）を使う
  - 不一致のメッセージに、未知の名前を現在のターゲットとして出さない（`this file targets platform 'baremetal' (current: baremetal)` のような自己矛盾した診断にしない）
  - `//! platform:` を書いていないファイルでは従来どおりで、`cm compile` はコード生成の段で同じエラーにし、`cm run` はホストのJITで実行する（#809）

```
error: unknown target 'baremetal'
valid targets: native, wasm, js, ts, web, bm, bm-x86, baremetal-arm, baremetal-x86, uefi
```

- `cm --help` のターゲットの一覧に `bm-x86` を加えた

### 振る舞いが変わる組み合わせ

- 通るようになる組み合わせ
  - `//! platform: baremetal` と `bm` は、ベアメタルの全ターゲットで通る
  - `//! platform: baremetal-arm`・`baremetal-x86`・`bm-x86` を書け、別名の `--target` でも通る
  - `//! platform: jit` は `cm run`・`cm test`・`native` の `cm compile` で通る（従来は存在しない `--target=jit` のときだけ一致していた）
  - `//! platform: verilog` と `systemverilog` を書け、`sv` の別名どうし（`//! platform: sv` と `--target=verilog` など）も一致する
  - `cm test` は、`//! platform: !js|sv` のように2つ目以降に `sv` などを書いた否定形のファイルを、JITのフローで実行する（従来はSVのフローへ送り、`(current: sv)` の不一致で失敗していた）
- 拒否されるようになる組み合わせ
  - 否定形は名前の集合で判定するので、同じターゲットの別の綴りも除く（従来の否定形は綴りの一致だけを見ていた）
    - `//! platform: !js` は `--target=ts` も、`//! platform: !ts` は `--target=js`（`--emit-js` を含む）も除く
    - `//! platform: !sv` は `--target=verilog` と `--target=systemverilog` も除く
    - `//! platform: !jit` は `native`（`cm run`・`cm test`・`native` の `cm compile`）を除く（従来は存在しない `--target=jit` だけを除き、`native` では通っていた）
    - `//! platform: !baremetal` と `!bm` は、ベアメタルの全ターゲットを除く（従来の `!baremetal` はどのターゲットも除かず、`!bm` は `--target=bm` だけを除いていた）
  - `//! platform:` を書いたファイルに名前の表に無い `--target`（`jit`、`baremetal` など）を付けると、未知のターゲットのエラーになる
    - 従来は、ディレクティブが通る組み合わせ（`//! platform: jit` と `--target=jit`、否定形の `//! platform: !sv` と `--target=nosuch` など）では、`cm run` がホストのJITで実行していた
    - `cm compile` は従来もコード生成の段で同じエラーになっていた
    - 従来の不一致のエラーになっていた組み合わせ（`//! platform: native` と `--target=jit` など）は、未知のターゲットのエラーに変わる
- `#[target(...)]` の選ばれ方が変わる組み合わせ
  - `cm compile --target=bm-x86` と `cm compile --target=ts` は、それぞれ `--target=baremetal-x86` と `--target=js` と同じ宣言を選ぶ
  - `cm run --target=js`・`ts`・`web` は、`cm compile --target=js` と同じ宣言を選ぶ（従来は `native` の宣言を選んでいた）
    - `cm run --target=web` は、`#[target(web)]` の宣言を選ばない
  - `#[target(ts)]`・`#[target("bm-x86")]`・`#[target(baremetal)]` は、従来は `native` とみなされていた
    - `native` のビルド（`cm run` を含む）では、これらの宣言が除かれる（否定形の `#[target(!ts)]` などは、逆に `native` のビルドで残る）
    - 例えば `#[target(native)]` と `#[target("bm-x86", wasm)]` の2つの版を持つ関数は、従来は `native` のビルドで重複定義のエラーになり、`#[target(ts)]` の版しか無い関数は `native` のビルドでも呼べていた
    - それぞれ、`--target=ts`（`js`）、`--target=bm-x86`（`baremetal-x86`）、ベアメタルのビルドで選ばれる
  - `#[target(ts)]`・`#[target(jit)]`・`#[target("bm-x86")]`・`#[target(baremetal)]` は警告されない
- 診断が変わる組み合わせ（終了コードはどれも従来と同じ `1`）
  - `cm run --target=wasm` と `sv`（`verilog`・`systemverilog` を含む）は、プログラムの中身によらず拒否の案内を出す（`cm test` のJITフローも同じ）
    - 従来は、拒否の前に次のエラーが出る組み合わせがあった
      - `//! platform:` の不一致（`//! platform: native` のファイルなど）
      - 構文エラーと型エラー
      - 「`main` が見つからない」エラー（`#[target(wasm)]` の版にだけ `main` があるプログラムなど）
      - JITで使えないサニタイザのエラー（`--sanitize=address` など）
    - 入力ファイルの指定が無いときと、ファイルを開けないときのエラーは従来どおり
  - `cm test` は、`//! platform: !native` と `!native|sv` のファイルを「JITでは実行できない」エラー（`test execution for platform '!native' is not supported (only sv or native/JIT)`）にする
    - 従来は、`//! platform:` の不一致のエラー（`this file targets platform '!native' (current: native)` など）になっていた
- 変わらない組み合わせ
  - `cm run --target=uefi` とベアメタルの名前の `--target` は、従来どおり `native` の宣言を選ぶ（ホストのJITで実行するため）
  - `//! platform:` の判定に使う現在のターゲットの決め方（`--target`、無ければ `--emit-js` なら `js`、それ以外は `native`）は、コマンドによらず従来どおり

## 段階分割

この変更は1回で入れる。理由は次のとおり。

1. 名前の表を1つにする変更は、列挙 `Target` の値を変える（ベアメタルをARMとx86に分け、`TS` を加える）
2. 旧来の変換関数 `string_to_target` と `target_to_string` は、この値の変更に合わせて削除する必要がある
3. 利用側の一部だけを表へ移すと、旧来の変換と表が同時に残り、`//! platform:` と `#[target(...)]` と `--target` の解釈がまた食い違う
4. #807 と #828 はどちらも名前の解釈の食い違いが原因なので、同じ表で直せば両方の判定表を単体テストで一度に固定できる

この変更に含めず、後で扱うものは次のとおり（「残課題」に詳細を書く）。

- `cm run --target=uefi` とベアメタルの名前の実行方法（#809）
- `#[target(...)]` でARMとx86を区別するかどうか（#874）
- `import` 先のファイルの `//! platform:` の検査（#862）
- `cm check` と `cm lint` の `--target` の扱い（#804・#806）

## 検討した代替案

- `kValidPlatforms` に `baremetal-x86` などを足すだけにする案
  - 別名どうしの一致と不一致のヒントが直らず、`#[target(...)]` の縮退も残る
  - 名前の表がさらに1つ増えるので採らなかった
- 条件に書いた `bm` を `baremetal-arm` だけに一致させる案
  - `#[target(bm)]` は従来からベアメタル全体に一致しており、#828 の期待（`--target=bm-x86` で `#[target(bm)]` の版を選ぶ）もこの意味を前提にしている
  - 従来の `//! platform:` のエラーメッセージも `baremetal/bm` と同列に案内していたので、条件の `bm` は `baremetal` と同じ意味にした
- `#[target(...)]` でもARMとx86を区別する案
  - 既存の宣言の選ばれ方が変わるので、#874 の変更として扱う
  - 判定を `target_attribute_matches` の1か所にまとめたので、区別する変更はこの関数の規則を外すだけで済む
- `cm run` の絞り込みを `native` のまま残し、`cm run --target=js` を拒否する案
  - `cm run --target=js` はJavaScriptへ変換してNode.jsで実行する機能として提供され、チュートリアルも `cm run --target=ts` を案内している
  - 実際に実行する出力先で絞り込む方が利用者の指定と一致するので採らなかった
- `cm run` も `--target` の値のまま絞り込む案（`cm run --target=web` は `web`、`cm run --target=uefi` は `uefi`）
  - `cm run --target=web` はNode.jsで実行するのに、ブラウザ向けの `#[target(web)]` の宣言を選ぶことになり、#828 の期待（`cm compile --target=js` と同じ宣言）と合わない
  - `cm run --target=uefi` とベアメタルの名前はホストのJITで実行するので、UEFIやベアメタル向けの宣言を選ぶとJITのリンクで失敗し、修正前に動いていたプログラムが動かなくなる
  - 実行方法と絞り込みを別々に決めると再び食い違うので、`run_execution_target` を共有する形にした
- `cm run --target=wasm` と `sv` の拒否を、従来どおりMIRへの変換の後に残す案
  - `native` と `wasm` のどちらで絞り込んでも、宣言の選ばれ方によって拒否の案内が型エラーや「`main` が見つからない」エラーに置き換わる組み合わせが残る
  - 実行できないことは `--target` だけで決まるので、ソースを処理する前に拒否する方が、プログラムの中身によらず同じ案内を出せる
- `cm run --target=wasm` と `sv` の拒否を、入力ファイルを読み込む前に行う案
  - `cm test` は `//! platform:` の値でJITとSVのフローを決めるので、`cm test --target=wasm` などのJITフローは、ファイルを読んでからでないと拒否できない
  - `cm run` と `cm test` で同じ位置にするため、`cm test` の振り分けの後に置いた
- `//! platform:` も `cm run` の実行先で判定する案
  - `cm run --target=uefi` に `//! platform: uefi` のファイルを渡すと「現在: `native`」の不一致になり、利用者が指定した `--target` と食い違う診断になるので採らなかった
- 名前の表に無い `--target` を、`//! platform:` の有無によらず全てのコマンドで未知のターゲットのエラーにする案
  - `cm run` に表に無い名前を付けたときの扱いは、`cm run --target=uefi` などをホストのJITで実行する問題と合わせて #809 で扱う
  - この変更では、`//! platform:` の判定に未知の名前を使わないことだけを保証する
- `//! platform: js` を `web` にも一致させて `#[target(js)]` と揃える案
  - `js|web` と書き分けている既存のファイルの判定が変わるので見送った

## テスト計画

- 単体テスト（`tests/unit/base/target/`）
  - `name_test.cpp` — 別名の正規化、条件に書ける名前、表の不変条件（`--target` に書ける名前は条件でも自分のターゲットに一致する）
  - `condition_test.cpp` — 次の判定
    - #807 の判定表（ベアメタルの全組み合わせ）と否定形
    - 不一致のヒントの候補
    - `cm test` の振り分けに使う `platform_directive_lists`（否定形はSVを列挙しない）
    - #828 の `#[target(...)]` の判定
- 統合テスト
  - `tests/baremetal/baremetal/platform/` — `//! platform:` の `baremetal`・`bm`・`baremetal-x86`・`bm-x86`・`baremetal-arm` のファイルをベアメタルのターゲットでコンパイルする
  - `tests/baremetal/baremetal/target-attribute/` — `#[target(baremetal)]` と `#[target("bm-x86")]` の宣言がベアメタルで選ばれ、`native` 版が除かれる
  - `tests/common/metaprogramming/preprocessor/target-attribute.cm` — `jit`・`llvm`・`llvm-wasm`・`js` の各バックエンドで、そのターゲットの宣言だけが残る
  - `tests/ts/cases/target-attribute.cm` — `cm compile --target=ts` と `cm run --target=ts` が `#[target(js)]` と `#[target(ts)]` の宣言を選ぶ
  - `tests/i18n/run_tests.sh` — 診断と `cm run` の実行結果
    - 不明な値の一覧、不一致のヒント、`//! platform:` を書いたファイルでの未知の `--target` のエラー（日英）
    - `--target=bm-x86` の宣言の選択と、`#[target(...)]` の名前の警告（`cm check` と `cm run` の両方）
    - `cm run --target=js`・`ts`・`web` が `js` の宣言を選ぶこと（`web` でも `#[target(web)]` の宣言を選ばない）
    - `cm run --target=uefi` と `--target=bm-x86` が `native` の宣言を選ぶこと
    - `native` の宣言しか持たないプログラムでも、`cm run --target=wasm`・`--target=sv` と `cm test --target=sv` が拒否の案内を出すこと
  - `tests/test_cm_test.sh` — `//! platform: !js|sv` のファイルを、`cm test` がJITのフローで実行すること
- テストランナー
  - `tests/runner/platform.sh` の `//! platform:` の判定を、コンパイラの名前の表と同じ意味にする
  - `llvm-baremetal` のバックエンドは、ディレクティブが許すアーキテクチャ（x86とARMのどちらか、または両方）だけでコンパイルする
- QEMUでの手動の確認
  - `//! platform: baremetal-x86` を書いたプログラムを `--target=bm-x86` でコンパイルしてQEMUで起動し、`#[target(bm)]` の版が動くことを確かめる
  - `--target=baremetal-arm` の出力は、ARMの命令と `#[target(bm)]` の版の呼び出しを逆アセンブルで確かめる

## 残課題

- `#[target("baremetal-arm")]` と `#[target("baremetal-x86")]` を区別しない（#874）
- `import` 先のファイルの `//! platform:` は検査しない（#862）
- `cm run --target=uefi` とベアメタルの名前の `--target` は、ホストのJITで実行される（#809）
  - 直すときは、`run_execution_target` の対応（これらを `native` として絞り込む）も合わせて変える
  - それまでは、`#ifdef __UEFI__` などの条件付きコンパイルと `#[target(...)]` の絞り込みの判定が食い違う
  - `//! platform:` を書いていないファイルでは、名前の表に無い `--target` も `cm run` がホストのJITで実行する
- `cm check` と `cm lint` は `--target` を絞り込みに使わない（#804）
- `cm lint` のベアメタルの判定 `is_baremetal_platform` は、名前の表を使わず `//! platform: bm` を認識しない（#806）
- 次の既存の問題は、この変更の対象外として別のissueで扱う
  - `--lang=ja` でも、有効なターゲットの一覧の行（`valid targets: ...`）が英語のまま出る
  - `cm run --emit-js` は、`//! platform:` を `js` として判定するのに、宣言を `native` として絞り込んでホストのJITで実行する
  - テストランナー（`tests/runner/platform.sh`）とコンパイラで、空白や大文字を含むディレクティブの読み取り方が違う
