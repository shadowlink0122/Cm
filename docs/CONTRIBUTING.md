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

## リリースプロセス

1. `feature/vX.Y.Z` ブランチを作成し、`VERSION` をブランチ名と一致させる
2. `docs/releases/vX.Y.Z.md` 作成
3. テスト実行
4. `feature/vX.Y.Z` から `main` へのPRを作成する
5. 必須チェック「関連Issueゲート」の通過を確認する
   - ラベル `P0`/`P1` のissueと、PR本文「## 関連Issue」節に記載したissueが全てクローズされるまで失敗し、マージできない
   - 優先度はラベルだけで判定する（タイトルだけに `[P0]`/`[P1]` があるissueは、ラベルの付け忘れとして警告に出る）
   - 「## 関連Issue」節は範囲表記（`#40〜#82` など）を使わず、1件ずつ記載する（コードブロックとHTMLコメントの中の番号は数えない）
   - 次のバージョンへ送るissueは、そのバージョンのマイルストーンを設定すると判定対象から外れる（「## 関連Issue」節に記載したissueも同様）
   - issueの起票やクローズなどの変更時と、issue自動クローズのワークフローの完了時は、`main` 上の再判定ワークフロー（`release-gate-refresh.yml`）がゲートを再実行する
6. `main` へsquashマージ
7. マージコミットへタグ作成: `git tag vX.Y.Z`

`main` はrulesetで必須チェックを課しているため、直接pushはできない（CIの修正もPR経由で反映する）。

---

**最終更新:** 2026-12-13
