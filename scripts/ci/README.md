# CI/CDスクリプト

GitHub Actionsワークフロー（`.github/workflows/`）の各ステップの実処理。
ワークフローYAMLは手順の宣言に徹し、ロジックは全てここの実行可能シェルスクリプトに分割されている。
ビルドとテストのジョブは `platform.yml` にあり、`ci.yml` がOSごとに1回ずつ呼ぶ。
`GITHUB_PATH`/`GITHUB_ENV`/`GITHUB_OUTPUT` はローカル実行時は `/dev/null` にフォールバックするため、CIと同じ処理をローカルで再現できる。

| スクリプト | 用途 | 使用ワークフロー |
|---|---|---|
| install_packages.sh <パッケージ>... | パッケージのインストール（Linux=apt / macOS=brew。失敗したら2回まで再試行する） | ほかの install_*.sh が使う |
| install_llvm.sh [ver] | LLVMインストール（Linux=apt / macOS=brew） | platform / release |
| install_clang_format.sh [ver] | clang-formatインストール（既にあれば何もしない） | ci (lint) |
| check_cpp_format.sh [ver] | C++フォーマット検査（make format-checkと同一対象） | ci (lint) |
| build_compiler.sh <type> <arch> [--testing] | CMake configure+ビルド | platform / release |
| verify_build.sh | 成果物検証（`cm` が動き、実行時ライブラリがあり、HTTPSが有効なこと） | platform / release |
| check_cm_format.sh | Cmのソースのフォーマット検査（make format-checkと同一対象） | platform (test) |
| install_wasmtime.sh | 固定したバージョンのwasmtimeのインストール+検証（macOSで取得に失敗したときはbrew。どちらも失敗したときは、警告を出してnodeで代わりをする） | platform (test) |
| install_sv_tools.sh | iverilogインストール（入れられなければ失敗） | platform (test) |
| install_lean.sh | elan（固定したバージョン）と `lean/lean-toolchain` の版のLeanのインストール+検証（既にelanがあればLeanの版だけをそろえる） | platform (lean-build / lean-check / lean-verify) |
| lean/shards.sh [yml] | `lean-verify` の `shard` の並びが、1から組の数までそろっていることの確認（検証されない組を防ぐ） | platform (lean-build) |
| lean/pack.sh <out> | Leanのビルドの結果のうち、`make verify-native-run`、`make verify-bnf-programs`、`make verify-bnf-output` に要るファイルを1つの `.tar.gz` にまとめる | platform (lean-build) |
| lean/unpack.sh <in> | `lean/pack.sh` でまとめたファイルを、Leanのビルドの場所に広げる | platform (lean-verify) |
| lean/sandbox.sh | `lake check` と `lake comparator` が使う隔離の仕組み（`bwrap`）を入れ、名前空間の制限を外す+検証 | platform (lean-check) |
| tests/run.sh <名前>... | `tests/list.txt` のテストを、渡した順に全て動かし、結果と件数を一覧にする（1つでも失敗すれば失敗。道具が無くて検査を飛ばしたテストと、15分で終わらないテストも失敗にする） | platform (test) |
| tests/limit.py <秒> <コマンド>... | コマンドを、時間の上限つきで動かす（macOSのランナーには `timeout` が無いため） | tests/run.sh が使う |
| tests/check.sh <OS> <JSON> | テストのジョブの一覧（`ci.yml` の `tests`）に、`tests/list.txt` のうちそのOSで動かす全てのテストが1つずつ入っていることの確認（動かないテストを防ぐ） | platform (build) |
| run_gtests.sh [dir] | ビルド済みの全てのgtest（`*_test`、既定は `build/bin`）を実行し、失敗したテストをAnnotationに出す（1件も無ければ失敗） | platform (test) |
| run_backend_tests.sh <target> | バックエンドスイート実行+FAIL行と件数のAnnotation出力（失敗したテストの一覧は、ジョブのサマリーにも出す） | platform (test) |
| run_benchmarks.sh | JITベンチマーク実行（かかった時間を、ジョブのサマリーに出す） | platform (test) |
| check_examples.sh | `examples` の型検査と、セルフホストのサンプルの通し実行 | platform (test) |
| check_version_branch.sh | VERSIONとブランチ名の整合 | version-check |
| check_release_note.sh | リリースノート存在確認 | version-check |
| check_tutorial_version.sh | チュートリアルのバージョン表記確認 | version-check |
| check_vscode_version.sh | VSCode拡張package.jsonのバージョン整合 | version-check |
| check_release_version.sh <ver> | リリース入力とVERSION/拡張の整合 | release |
| release-gate.sh | リリースPRの関連issueの解決チェック（PR本文「## 関連Issue」節に記載したissueが全てクローズ済みか。優先度ラベルは使わず、合格と判定したissueも一覧に出す。ローカルは `PR_NUMBER=<番号>` を指定して実行） | release-gate |
| release-gate-refresh.sh | issue変更時とissue自動クローズの完了時に、オープン中のリリースPRの解決チェックを再実行 | release-gate-refresh |
| install_extension_deps.sh | VSCode拡張の依存パッケージのインストール（`pnpm-lock.yaml` の版をそのまま入れる） | ci (extension-lint) |
| package_vscode_extension.sh | VSCode拡張の.vsixパッケージング | ci (extension-lint) / platform (test) / release |
| build_dist.sh <ver> <arch> | 配布物tar.gz構築 | platform (test) / release |
| check_dist.sh <tar.gz> | 配布物を広げて、リポジトリの外で `cm` が使えることの確認 | platform (test) / release |
| tests/dist.sh | リリースと同じ手順での、配布物の作成と確認 | platform (test) |
