---
title: Contributing
---

# Contributing to Cm

Cm言語プロジェクトへの貢献ガイドです。

## ディレクトリ構造

```
Cm/
├── src/                     # ソースコード
│   ├── frontend/           # Lexer, Parser, AST, Types
│   │   ├── lexer/
│   │   ├── parser/
│   │   ├── ast/
│   │   └── types/
│   │       └── checking/   # 型チェック（分割）
│   ├── hir/                # 高レベル中間表現
│   │   └── lowering/
│   ├── mir/                # 中レベル中間表現
│   │   ├── lowering/
│   │   └── optimizations/
│   ├── codegen/            # コード生成
│   │   ├── interpreter/
│   │   ├── js/
│   │   └── llvm/
│   │       ├── native/
│   │       └── wasm/
│   ├── diagnostics/        # 診断システム
│   │   └── definitions/    # エラー/警告/Lint定義
│   ├── fmt/                # フォーマッタ
│   └── common/             # 共通ユーティリティ
├── docs/                    # ドキュメント
│   ├── tutorials/          # チュートリアル（ja/en）
│   ├── design/             # 設計ドキュメント
│   ├── archive/            # アーカイブ
│   ├── releases/           # リリースノート
│   └── flyer/              # フライヤー
├── tests/                   # テスト
│   ├── test_programs/      # Cmテストプログラム
│   └── *.cpp               # C++ユニットテスト
├── std/                     # 標準ライブラリ
└── examples/                # サンプルコード
```

## ファイル命名規約

### C++ソース

| 種類 | 規約 | 例 |
|------|------|-----|
| ソースファイル | `snake_case.cpp` | `lexer.cpp` |
| ヘッダファイル | `snake_case.hpp` | `lexer.hpp` |
| クラス名 | `PascalCase` | `class Lexer` |
| 関数名 | `snake_case` | `void parse_expr()` |
| 定数 | `SCREAMING_CASE` | `MAX_TOKENS` |
| 名前空間 | `snake_case` | `namespace cm::frontend` |

### ドキュメント

| 種類 | 規約 | 例 |
|------|------|-----|
| 設計ドキュメント | `lowercase.md` | `enum_design.md` |
| リリースノート | `vX.Y.Z.md` | `v0.13.0.md` |

### テスト

| 種類 | 規約 | 例 |
|------|------|-----|
| 単体テスト | `*_test.cpp` | `lexer_test.cpp` |
| テストファイル | `*.cm` | `hello.cm` |
| 期待出力 | `*.expected` | `hello.expected` |

---

## コーディング規約

### C++20

```cpp
// ヘッダガード
#pragma once

// 名前空間
namespace cm::frontend {

// クラス定義
class Lexer {
public:
    // コンストラクタ
    explicit Lexer(std::string_view source);
    
    // メソッド
    std::vector<Token> tokenize();
    
private:
    // メンバ変数（末尾アンダースコア）
    std::string source_;
    size_t pos_;
};

} // namespace cm::frontend
```

### フォーマット

```bash
# clang-formatで自動整形
clang-format -i src/**/*.cpp src/**/*.hpp

# Cmコードのフォーマット
./cm fmt <file.cm>
```

---

## ブランチ戦略

```
main          # 安定版
├── develop   # 開発ブランチ
├── feature/* # 機能開発
├── fix/*     # バグ修正
└── release/* # リリース準備
```

## コミットメッセージ

日本語で記載します。

```
<種類>: <要約>

<詳細>

<種類>:
- feat: 新機能
- fix: バグ修正
- docs: ドキュメント
- refactor: リファクタリング
- test: テスト
- chore: その他
```

例:
```
feat: HIRにパターンマッチを追加

- HirMatch, HirMatchArm ノードを追加
- AST→HIR変換を実装
- tests/unit/hir/match_test.cpp を追加
```

---

## プルリクエスト

1. `develop` からブランチを作成
2. 変更を実装
3. `cm fmt && cm lint` を実行
4. テストを追加・実行 (`make tip`)
5. PRを作成

### PRテンプレート

```markdown
## 概要
<!-- 変更内容 -->

## 変更種類
- [ ] 新機能
- [ ] バグ修正
- [ ] リファクタリング
- [ ] ドキュメント

## テスト
- [ ] 単体テスト追加
- [ ] 既存テスト通過

## チェックリスト
- [ ] コードフォーマット済み
- [ ] ドキュメント更新済み
```

---

## Leanによる検証

`cm` の出力がCmの意味論どおりに動くことを、Leanの証明と実行の照合で確かめる（対象はnativeバックエンドで、検証項目を1つずつ足している）。
`make test` には含めないので、コード生成、最適化、型変換、ランタイムを変えたときに手元で実行する。
CIでは、他のテストと同じ条件（`main` 向けのPRなど）で、LinuxとmacOSの両方で実行する。

```sh
make build
make verify-native
```

- Leanは `scripts/ci/install_lean.sh` で入れる（準備と結果の読み方は `lean/README.md` にある）
- 失敗したら `.tmp/verify/native/report.md` の「新しい失敗」を見る
  - 証明の反例は、実行でも違えば `cm` の不具合であり、実行では一致すれば意味論か変換の誤りを疑う
- すぐに直せない不具合は、issueを起票してから `lean/known-failures/native/<検証項目>.json` に組み合わせを1件ずつ登録する
  - 直ったら登録を消す（登録したまま成功すると失敗になる）
- 1つの項目だけを確かめるときは、`make verify-native ITEM=CM-OP-02` のように番号を渡す
- 検証項目は、1つにつき1つのPRで、新しいファイルだけを足す（手順は `lean/README.md` の「検証項目の足し方」にある）
- `lean/CmVerify/Spec/` と `lean/CmVerify/Target/` を変えるPRは、`docs/design/CANONICAL_SPEC.md` の該当の節と照らしてレビューする

---

## リリースプロセス

1. `feature/vX.Y.Z` ブランチを作成し、`VERSION` をブランチ名と一致させる
2. `docs/releases/vX.Y.Z.md` 作成
3. テスト実行
4. `feature/vX.Y.Z` から `main` へのPRを作成する
5. 必須チェック「関連issueの解決チェック」の通過を確認する
   - PR本文「## 関連Issue」節に記載したissue（そのリリースで解決するissue）が全てクローズされるまで失敗し、マージできない
   - 判定の対象は記載したissueだけで、優先度ラベル（`P0`/`P1`）とマイルストーンは使わない（次のバージョンへ送るissueは記載しなければ、openのままでもリリースを止めない）
   - 「## 関連Issue」節は範囲表記（`#40〜#82` など）を使わず、1件ずつ記載する（コードブロック、インラインコード、HTMLコメントの中の番号は数えず、PRへの参照は判定の対象外）
   - 「## 関連Issue」節が無い場合と、記載した番号のissueが存在しない場合も失敗する（解決するissueが無いリリースは節だけを置く）
   - 判定の結果はジョブのサマリーに出し、誤判定に気づけるよう、合格と判定したissue（クローズ済み）もクローズ日つきで1件ずつ一覧にする
   - 完了以外の理由（対応しない、重複）でクローズしたissueは合格のまま警告する（このリリースで解決したissueかを確認する）
   - 記載したissueのクローズや再オープンなどの変更時と、issue自動クローズのワークフローの完了時は、`main` 上の再判定ワークフロー（`release-gate-refresh.yml`）がこのチェックを再実行する
6. `main` へsquashマージ
7. マージコミットへタグ作成: `git tag vX.Y.Z`

`main` はrulesetで必須チェックを課しているため、直接pushはできない（CIの修正もPR経由で反映する）。

---

**最終更新:** 2026-12-14
