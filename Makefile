# Cm Language Makefile
# 便利なコマンドをmakeで実行できるようにします

# 設定
CM := ./cm
BUILD_DIR := build
# ターゲットアーキテクチャ（デフォルト: LLVMホストターゲットから自動検出）
# 使用例: make build ARCH=arm64 / make build ARCH=x86_64
ARCH ?= $(shell llvm-config --host-target 2>/dev/null | cut -d- -f1 || uname -m)

# OS判定
UNAME_S := $(shell uname -s)

ifeq ($(UNAME_S),Darwin)
  # ========================================
  # macOS: Homebrew前提
  # ========================================

  # アーキテクチャに応じたHomebrewプレフィックスを自動設定
  ifeq ($(ARCH),arm64)
    BREW_PREFIX ?= /opt/homebrew
  else ifeq ($(ARCH),aarch64)
    BREW_PREFIX ?= /opt/homebrew
  else
    BREW_PREFIX ?= /usr/local
  endif

  # LLVM/OpenSSLパスの自動設定
  LLVM_PREFIX := $(BREW_PREFIX)/opt/llvm@17
  OPENSSL_PREFIX := $(BREW_PREFIX)/opt/openssl@3

  # CMake共通フラグ（Homebrew依存のパスを統一）
  CMAKE_ARCH_FLAGS := \
    -DCM_TARGET_ARCH=$(ARCH) \
    -DCMAKE_PREFIX_PATH="$(LLVM_PREFIX);$(OPENSSL_PREFIX)" \
    -DOPENSSL_ROOT_DIR=$(OPENSSL_PREFIX) \
    -DOPENSSL_SSL_LIBRARY=$(OPENSSL_PREFIX)/lib/libssl.dylib \
    -DOPENSSL_CRYPTO_LIBRARY=$(OPENSSL_PREFIX)/lib/libcrypto.dylib \
    -DOPENSSL_INCLUDE_DIR=$(OPENSSL_PREFIX)/include \
    -DCMAKE_C_COMPILER=/usr/bin/clang \
    -DCMAKE_CXX_COMPILER=/usr/bin/clang++

  # ビルド時の環境変数（x86 LDFLAGSの混入防止）
  BUILD_ENV := \
    LDFLAGS="-L$(LLVM_PREFIX)/lib -L$(OPENSSL_PREFIX)/lib" \
    CPPFLAGS="-I$(LLVM_PREFIX)/include -I$(OPENSSL_PREFIX)/include" \
    PATH="$(LLVM_PREFIX)/bin:$(BREW_PREFIX)/bin:$(PATH)"

else
  # ========================================
  # Linux: システムパッケージ前提
  # ========================================

  # CMakeフラグ（システムのfind_packageに任せる）
  CMAKE_ARCH_FLAGS := \
    -DCM_TARGET_ARCH=$(ARCH)

  # LLVM_DIRが設定されている場合はそれを使用
  ifneq ($(LLVM_DIR),)
    CMAKE_ARCH_FLAGS += -DLLVM_DIR=$(LLVM_DIR)
  endif

  # ビルド時の環境変数
  BUILD_ENV :=

endif

# デフォルトターゲット
.PHONY: help
help:
	@echo "Cm Language - Make Commands"
	@echo ""
	@echo "Build Commands:"
	@echo "  make all            - ビルド（テスト含む）"
	@echo "  make build          - コンパイラ + ランタイムのビルド"
	@echo "  make build-compiler - コンパイラのみビルド"
	@echo "  make libs           - ランタイムライブラリのビルド"
	@echo "  make build-all      - テストを含む全ビルド"
	@echo "  make configure      - CMake configure (明示的再構成)"
	@echo "  make release        - リリースビルド"
	@echo "  make update-docs-version - チュートリアルのバージョン表記をVERSIONに追従"
	@echo "  make check-docs-version  - バージョン表記の乖離チェック（CI用）"
	@echo "  make dist           - 配布用アーカイブ作成 (.tar.gz)"
	@echo "  make install        - ~/.cm/ にインストール"
	@echo "  make uninstall      - ~/.cm/ からアンインストール"
	@echo "  make clean          - ビルドディレクトリをクリーン"
	@echo "  make rebuild        - クリーン後に再ビルド"
	@echo ""
	@echo "Architecture Options:"
	@echo "  ARCH=arm64   - ARM64ビルド（デフォルト: LLVM自動検出）"
	@echo "  ARCH=x86_64  - x86_64ビルド"
	@echo "  例: make build ARCH=x86_64"
	@echo ""
	@echo "Test Commands (Unit Tests):"
	@echo "  make test           - 全テスト実行（unit + integration）"
	@echo "  make test-unit      - C++ユニットテストのみ"
	@echo "  make test-regression  - C++回帰テスト（パイプライン段階のgtest）のみ"
	@echo "  make test-lexer     - Lexerテストのみ"
	@echo "  make test-hir       - HIR Loweringテストのみ"
	@echo "  make test-mir       - MIR Loweringテストのみ"
	@echo "  make test-opt       - 最適化テストのみ"
	@echo ""
	@echo "Test Commands (LLVM Backend):"
	@echo "  make test-llvm        - LLVM ネイティブテスト (O3)"
	@echo "  make test-llvm-wasm   - LLVM WebAssemblyテスト (Oz)"
	@echo "  make test-llvm-all    - すべてのLLVMテスト"
	@echo ""
	@echo "Test Commands (Optimization Levels):"
	@echo "  make test-interpreter-o0/o1/o2/o3  - インタプリタ最適化レベル別テスト（シリアル）"
	@echo "  make test-llvm-o0/o1/o2/o3         - LLVM最適化レベル別テスト（シリアル）"
	@echo "  make test-llvm-wasm-o0/o1/o2/o3    - WASM最適化レベル別テスト（シリアル）"
	@echo "  make test-js-o0/o1/o2/o3           - JS最適化レベル別テスト（シリアル）"
	@echo ""
	@echo "Test Commands (Optimization Levels - Parallel):"
	@echo "  make test-*-o0/o1/o2/o3-parallel   - パラレル実行版（高速）"
	@echo ""
	@echo "Test Commands (All Optimization Levels):"
	@echo "  make test-interpreter-all-opts     - インタプリタ全最適化レベルテスト"
	@echo "  make test-llvm-all-opts            - LLVM全最適化レベルテスト"
	@echo "  make test-llvm-wasm-all-opts       - WASM全最適化レベルテスト"
	@echo "  make test-js-all-opts              - JS全最適化レベルテスト"
	@echo "  make test-all-opts                 - 全プラットフォーム・全最適化レベルテスト"
	@echo ""
	@echo "Test Commands (Baremetal/UEFI):"
	@echo "  make test-baremetal   - ベアメタルコンパイルテスト"
	@echo "  make test-uefi        - UEFIコンパイルテスト"
	@echo ""
	@echo "Test Commands (SystemVerilog/Hardware):"
	@echo "  make test-sv          - SystemVerilogテスト (Cm→SV変換 + Verilator lint)"
	@echo "  make test-sv-parallel - SystemVerilogテスト（並列）"
	@echo "  make test-sv-o0/o1/o2/o3 - SystemVerilog最適化レベル別テスト"
	@echo ""
	@echo "Verification Commands (Lean, make test には含めない):"
	@echo "  make verify-proofs    - Leanの意味論の例の証明と、検証の仕組みの規則の検査、証明の外部の検査（Linuxだけ）"
	@echo "  make verify-bnf       - docs/bnf/ の文法の検査と、文法で .cm を字句に分け、構文解析できることの確認、バックエンドの対応表との照合、nativeのテストをnativeの文法で読めることの確認"
	@echo "  make verify-bnf-programs - ビルドせずに、文法の選択肢ごとの最小のプログラムを、./cm が構文エラーにしないことと、nativeの文法の @reject の選択肢だけを ./cm が拒否することを確かめる"
	@echo "  make verify-bnf-output - ビルドせずに、./cm が最適化なしで出力するLLVM IRが出力の文法に合い、文法の形が全て現れることを確かめる"
	@echo "  make verify-native    - nativeの検証（証明と実行の照合。LEVEL=quick|full SEED=N VERIFY_OPT=0,3 ITEM=番号 SHARD=組の番号/組の数 VERIFY_LIMIT=分）"
	@echo "  make verify-native-run - ビルドせずに、nativeの検証だけを動かす（指定は verify-native と同じ）"
	@echo "  make verify           - BNFの検査と、検証できる全てのバックエンド"
	@echo ""
	@echo "  make test-all         - すべてのテストを実行"
	@echo ""
	@echo "Run Commands:"
	@echo "  make run FILE=<file>       - Cmファイルを実行"
	@echo "  make run-debug FILE=<file> - デバッグモードで実行"
	@echo ""
	@echo "Development Commands:"
	@echo "  make format       - C++コードを自動フォーマット"
	@echo "  make format-check - フォーマットをチェック"
	@echo "  make lint         - C++コードを静的解析(clang-tidy)"
	@echo ""
	@echo "x86_64 Debug Commands (macOS Rosetta):"
	@echo "  make build-x86    - x86_64用コンパイラをビルド"
	@echo "  make test-x86     - x86_64でテスト実行（Rosetta経由）"
	@echo "  make debug-x86 FILE=<file> - x86_64で特定テストをデバッグ"
	@echo "  make clean-x86    - x86_64ビルドをクリーン"
	@echo ""
	@echo "Quick Shortcuts:"
	@echo "  make b   - build"
	@echo "  make t   - test (unit + integration)"
	@echo "  make tu  - test-unit (C++ unit tests only)"
	@echo "  make tr  - test-regression (C++ regression tests)"
	@echo "  make tuf - test-uefi"
	@echo "  make ta  - test-all"
	@echo "  make tao - test-all-opts (全最適化レベルテスト)"
	@echo "  make tl  - test-llvm"
	@echo "  make tw  - test-llvm-wasm"
	@echo "  make tla - test-llvm-all"
	@echo "  make tj  - test-js"
	@echo "  make tjp - test-js-parallel"
	@echo "  make tjit - test-jit"
	@echo "  make tjitp - test-jit-parallel"
	@echo "  make ti0/ti1/ti2/ti3 - インタプリタ O0-O3（シリアル）"
	@echo "  make tl0/tl1/tl2/tl3 - LLVM O0-O3（シリアル）"
	@echo "  make tw0/tw1/tw2/tw3 - WASM O0-O3（シリアル）"
	@echo "  make tj0/tj1/tj2/tj3 - JS O0-O3（シリアル）"
	@echo "  make tjit0/tjit1/tjit2/tjit3 - JIT O0-O3（シリアル）"
	@echo "  make tsv/tsvp - SystemVerilog（シリアル/パラレル）"
	@echo "  make tip0/tip1/tip2/tip3 - インタプリタ O0-O3（パラレル）"
	@echo "  make tlp0/tlp1/tlp2/tlp3 - LLVM O0-O3（パラレル）"
	@echo "  make twp0/twp1/twp2/twp3 - WASM O0-O3（パラレル）"
	@echo "  make tjp0/tjp1/tjp2/tjp3 - JS O0-O3（パラレル）"
	@echo "  make tjitp0/tjitp1/tjitp2/tjitp3 - JIT O0-O3（パラレル）"

# ========================================
# Build Commands
# ========================================

.PHONY: all
all: build

# CMake configure（初回 or 明示的に実行）
.PHONY: configure
configure:
	@echo "Configuring CMake (debug mode, arch=$(ARCH))..."
	@$(BUILD_ENV) cmake -B $(BUILD_DIR) -DCMAKE_BUILD_TYPE=Debug -DCM_USE_LLVM=ON $(CMAKE_ARCH_FLAGS)
	@echo "✅ Configure complete!"

.PHONY: configure-release
configure-release:
	@echo "Configuring CMake (release mode, arch=$(ARCH))..."
	@$(BUILD_ENV) cmake -B $(BUILD_DIR) -DCMAKE_BUILD_TYPE=Release -DCM_USE_LLVM=ON $(CMAKE_ARCH_FLAGS)
	@echo "✅ Configure complete!"

.PHONY: configure-test
configure-test:
	@echo "Configuring CMake (debug mode with tests, arch=$(ARCH))..."
	@$(BUILD_ENV) cmake -B $(BUILD_DIR) -DCMAKE_BUILD_TYPE=Debug -DCM_USE_LLVM=ON -DBUILD_TESTING=ON $(CMAKE_ARCH_FLAGS)
	@echo "✅ Configure complete!"

# コンパイラのみビルド（configureは初回のみ自動実行）
.PHONY: build-compiler
build-compiler:
	@if [ ! -f $(BUILD_DIR)/CMakeCache.txt ]; then \
		echo "初回ビルド: CMake configureを実行..."; \
		$(BUILD_ENV) cmake -B $(BUILD_DIR) -DCMAKE_BUILD_TYPE=Debug -DCM_USE_LLVM=ON $(CMAKE_ARCH_FLAGS); \
	fi
	@$(BUILD_ENV) cmake --build $(BUILD_DIR) -j$$(sysctl -n hw.ncpu 2>/dev/null || nproc)
	@echo "✅ Compiler build complete! ($(ARCH))"

# コンパイラ + ランタイムライブラリをビルド
.PHONY: build
build: build-compiler libs
	@echo "✅ Build complete! ($(ARCH))"

.PHONY: libs
libs:
	@echo "Building runtime libraries (arch=$(ARCH))..."
	@$(MAKE) -C libs/native ARCH=$(ARCH) all-with-wasm
	@echo "✅ Runtime libraries build complete!"

.PHONY: libs-clean
libs-clean:
	@$(MAKE) -C libs/native clean

.PHONY: build-all
build-all:
	@if [ ! -f $(BUILD_DIR)/CMakeCache.txt ] || ! grep -q 'BUILD_TESTING:BOOL=ON' $(BUILD_DIR)/CMakeCache.txt 2>/dev/null; then \
		echo "テスト有効で CMake configureを実行..."; \
		$(BUILD_ENV) cmake -B $(BUILD_DIR) -DCMAKE_BUILD_TYPE=Debug -DCM_USE_LLVM=ON -DBUILD_TESTING=ON $(CMAKE_ARCH_FLAGS); \
	fi
	@$(BUILD_ENV) cmake --build $(BUILD_DIR) -j$$(sysctl -n hw.ncpu 2>/dev/null || nproc)
	@$(MAKE) libs
	@echo "✅ Build complete (with tests, $(ARCH))!"

.PHONY: release
release:
	@if [ ! -f $(BUILD_DIR)/CMakeCache.txt ] || ! grep -q 'CMAKE_BUILD_TYPE:STRING=Release' $(BUILD_DIR)/CMakeCache.txt 2>/dev/null; then \
		echo "リリースモードで CMake configureを実行..."; \
		$(BUILD_ENV) cmake -B $(BUILD_DIR) -DCMAKE_BUILD_TYPE=Release -DCM_USE_LLVM=ON $(CMAKE_ARCH_FLAGS); \
	fi
	@$(BUILD_ENV) cmake --build $(BUILD_DIR) -j$$(sysctl -n hw.ncpu 2>/dev/null || nproc)
	@$(MAKE) libs
	@echo "✅ Release build complete! ($(ARCH))"

# チュートリアルのバージョンバッジをVERSIONファイルに追従させる
.PHONY: update-docs-version check-docs-version
update-docs-version:
	@python3 scripts/update_tutorial_version.py

check-docs-version:
	@python3 scripts/update_tutorial_version.py --check

# ============================================================
# VSCode拡張: ビルド (.vsix生成) / ローカルインストール
# ============================================================
# pnpm run package は prepackage(verify-version) で package.json と
# VERSION ファイルの整合を検証してから .vsix を生成する
.PHONY: vscode-extension
vscode-extension:
	@echo "VSCode拡張をビルド中..."
	@cd vscode-extension && pnpm install --silent && pnpm run package
	@echo "✅ VSCode拡張ビルド完了:"
	@ls -lh vscode-extension/cm-language-*.vsix | awk '{print "  " $$9 " (" $$5 ")"}'

.PHONY: install-vscode-extension
install-vscode-extension: vscode-extension
	@VERSION=$$(cat VERSION | tr -d '[:space:]'); \
	CODE_BIN=$$(command -v code || true); \
	if [ -z "$$CODE_BIN" ] && [ -x "/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code" ]; then \
		CODE_BIN="/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code"; \
	fi; \
	if [ -z "$$CODE_BIN" ]; then \
		echo "エラー: code コマンドが見つかりません。"; \
		echo "VSCodeのコマンドパレット（Cmd+Shift+P）で 'Shell Command: Install code command in PATH' を実行するか、"; \
		echo "次を手動で実行してください: <VSCodeのcodeバイナリ> --install-extension vscode-extension/cm-language-$$VERSION.vsix"; \
		exit 1; \
	fi; \
	"$$CODE_BIN" --install-extension "vscode-extension/cm-language-$$VERSION.vsix" && \
	echo "✅ VSCode拡張をインストールしました (cm-language-$$VERSION)"

# 配布物ビルド（dist/ にtar.gzを作成。手順はリリースのワークフローと同じ）
# 含まれるもの: コンパイラ, stdランタイム, 標準ライブラリ, VSCode拡張, チュートリアル, examples, README
.PHONY: dist
dist: release
	@scripts/ci/package_vscode_extension.sh
	@scripts/ci/build_dist.sh "$$(tr -d '[:space:]' < VERSION)" $(ARCH)

# インストール: ~/.cm/bin/cm と ~/.cm/lib/ にインストール
CM_INSTALL_DIR = $(HOME)/.cm

.PHONY: install
install: release
	@echo "=========================================="
	@echo "  Cm インストール"
	@echo "=========================================="
	@mkdir -p $(CM_INSTALL_DIR)/bin
	@mkdir -p $(CM_INSTALL_DIR)/lib
	@cp -L $(CM) $(CM_INSTALL_DIR)/bin/cm
	@cp build/lib/*.o $(CM_INSTALL_DIR)/lib/ 2>/dev/null || true
	@cp build/lib/*.a $(CM_INSTALL_DIR)/lib/ 2>/dev/null || true
	@rm -rf $(CM_INSTALL_DIR)/libs
	@cp -R libs $(CM_INSTALL_DIR)/libs
	@echo ""
	@echo "✅ インストール完了!"
	@echo "  バイナリ: $(CM_INSTALL_DIR)/bin/cm"
	@echo "  ライブラリ: $(CM_INSTALL_DIR)/lib/"
	@echo "  モジュール: $(CM_INSTALL_DIR)/libs/"
	@echo ""
	@if echo "$$PATH" | grep -q "$(CM_INSTALL_DIR)/bin"; then \
		echo "  PATHは設定済みです"; \
	else \
		echo "  以下をシェル設定ファイルに追加してください:"; \
		echo ""; \
		echo "    export PATH=\"$(CM_INSTALL_DIR)/bin:\$$PATH\""; \
		echo ""; \
		echo "  例: echo 'export PATH=\"$(CM_INSTALL_DIR)/bin:\$$PATH\"' >> ~/.zshrc"; \
	fi
	@echo "=========================================="

.PHONY: uninstall
uninstall:
	@echo "Cm をアンインストール中..."
	@rm -rf $(CM_INSTALL_DIR)
	@echo "✅ $(CM_INSTALL_DIR) を削除しました"
	@echo "  シェル設定ファイルからPATH設定も削除してください"

.PHONY: clean
clean:
	@echo "Cleaning build directory..."
	@rm -rf $(CM) $(BUILD_DIR) .tmp/* .cm-cache
	@find . -name "*.o" -not -path "./build/*" -not -path "./.git/*" -delete 2>/dev/null || true
	@find . -name "*.EFI" -not -path "./.git/*" -delete 2>/dev/null || true
	@find . -name "*.lib" -not -path "./build/*" -not -path "./.git/*" -delete 2>/dev/null || true
	@find . -maxdepth 1 -name "*.sv" -delete 2>/dev/null || true
	@find . -maxdepth 1 -name "*.vcd" -delete 2>/dev/null || true
	@find . -maxdepth 1 -name "*.vvp" -delete 2>/dev/null || true
	@echo "✅ Clean complete!"

.PHONY: rebuild
rebuild: clean build-all


# ========================================
# x86_64 Debug Commands (macOS Rosetta)
# ========================================

# x86_64用ビルドディレクトリ
BUILD_DIR_X86 := build-x86_64

# x86_64用コンパイラをビルド（Rosettaでテスト実行用）
# ツールチェーンファイル: cmake/toolchains/x86_64-apple-darwin.cmake
.PHONY: build-x86
build-x86:
	@if [ "$$(uname -s)" != "Darwin" ]; then \
		echo "❌ This target is only available on macOS"; \
		exit 1; \
	fi
	@echo "Building x86_64 compiler (for Rosetta testing)..."
	@rm -rf $(BUILD_DIR_X86)
	@BREW_PREFIX=/usr/local && \
	LLVM_PREFIX=$${BREW_PREFIX}/opt/llvm@17 && \
	OPENSSL_PREFIX=$${BREW_PREFIX}/opt/openssl@3 && \
	if [ ! -d "$${LLVM_PREFIX}" ]; then \
		echo "❌ x86_64 LLVM not found. Install with:"; \
		echo "   arch -x86_64 /usr/local/bin/brew install llvm@17 openssl@3"; \
		exit 1; \
	fi && \
	arch -x86_64 cmake -B $(BUILD_DIR_X86) \
		-DCMAKE_TOOLCHAIN_FILE=cmake/toolchains/x86_64-apple-darwin.cmake \
		-DCMAKE_BUILD_TYPE=Debug \
		-DCM_USE_LLVM=ON \
		-DCM_TARGET_ARCH=x86_64 \
		-DLLVM_DIR=$${LLVM_PREFIX}/lib/cmake/llvm \
		-DCMAKE_PREFIX_PATH="$${LLVM_PREFIX};$${OPENSSL_PREFIX}" \
		-DOPENSSL_ROOT_DIR=$${OPENSSL_PREFIX} \
		-DOPENSSL_SSL_LIBRARY=$${OPENSSL_PREFIX}/lib/libssl.dylib \
		-DOPENSSL_CRYPTO_LIBRARY=$${OPENSSL_PREFIX}/lib/libcrypto.dylib \
		-DOPENSSL_INCLUDE_DIR=$${OPENSSL_PREFIX}/include \
		-DCMAKE_C_COMPILER=/usr/bin/clang \
		-DCMAKE_CXX_COMPILER=/usr/bin/clang++ \
		-DCMAKE_EXE_LINKER_FLAGS="-L$${LLVM_PREFIX}/lib" && \
	arch -x86_64 cmake --build $(BUILD_DIR_X86) --target cm -j$$(sysctl -n hw.ncpu) && \
	mv cm cm-x86 && \
	install_name_tool -change /opt/homebrew/opt/llvm@17/lib/libLLVM.dylib /usr/local/opt/llvm@17/lib/libLLVM.dylib cm-x86 2>/dev/null || true && \
	install_name_tool -change /opt/homebrew/opt/llvm@17/lib/libunwind.1.dylib /usr/local/opt/llvm@17/lib/libunwind.1.dylib cm-x86 2>/dev/null || true && \
	install_name_tool -change /opt/homebrew/opt/openssl@3/lib/libssl.3.dylib /usr/local/opt/openssl@3/lib/libssl.3.dylib cm-x86 2>/dev/null || true && \
	install_name_tool -change /opt/homebrew/opt/openssl@3/lib/libcrypto.3.dylib /usr/local/opt/openssl@3/lib/libcrypto.3.dylib cm-x86 2>/dev/null || true && \
	echo "✅ x86_64 build complete! Binary: cm-x86"

# x86_64用テスト実行（Rosettaで実行）
.PHONY: test-x86
test-x86: build-x86
	@echo "Running x86_64 tests via Rosetta..."
	@CM_EXECUTABLE=./cm-x86 OPT_LEVEL=3 tests/unified_test_runner.sh -b llvm -p
	@echo "✅ x86_64 tests completed!"

# x86_64で特定のテストをデバッグ実行
# 使用例: make debug-x86 FILE=tests/common/functions/recursive_function.cm
.PHONY: debug-x86
debug-x86: build-x86
	@if [ -z "$(FILE)" ]; then \
		echo "Usage: make debug-x86 FILE=<test.cm>"; \
		exit 1; \
	fi
	@echo "=== x86_64 Debug: $(FILE) ==="
	@echo "--- Compiling ---"
	@./cm-x86 compile -O3 -o /tmp/debug_x86_test $(FILE) 2>&1 || true
	@echo ""
	@echo "--- Running via Rosetta ---"
	@if [ -f /tmp/debug_x86_test ]; then \
		/tmp/debug_x86_test 2>&1; \
		echo "Exit code: $$?"; \
	else \
		echo "Compilation failed"; \
	fi

# x86_64用クリーン
.PHONY: clean-x86
clean-x86:
	@rm -rf $(BUILD_DIR_X86) cm-x86
	@echo "✅ x86_64 build cleaned!"

# ショートカット
.PHONY: bx tx dx
bx: build-x86
tx: test-x86
dx: debug-x86


# ========================================
# Unit Test Commands (C++ tests via ctest)
# ========================================

.PHONY: test-unit
test-unit:
	@echo "Running C++ unit tests..."
	@ctest --test-dir $(BUILD_DIR) -L unit --no-tests=error --output-on-failure
	@echo ""
	@echo "✅ All unit tests passed!"

# C++回帰テスト（プロセス内でコンパイルパイプラインの段階を通すgtest。
# Cmプログラムは tests/regression/cases/ の .cm ファイルから読み込む。
# 「integration」はリリースビルドのcmバイナリに対する機能テスト
# （test-interpreter/-llvm/-js/-sv等のバックエンドスイート）を指す）
.PHONY: test-regression
test-regression:
	@echo "Running C++ regression tests..."
	@ctest --test-dir $(BUILD_DIR) -L regression --no-tests=error --output-on-failure
	@echo ""
	@echo "✅ All regression tests passed!"

# 旧名エイリアス（削除予定）
.PHONY: test-integration
test-integration: test-regression

# cm test コマンドのE2Eテスト（JIT/SVディスパッチ）
.PHONY: test-cm-test
test-cm-test:
	@echo "Running cm test command E2E tests..."
	@tests/test_cm_test.sh

.PHONY: test-i18n
test-i18n:
	@echo "Running i18n / error message E2E tests..."
	@tests/i18n/run_tests.sh

# libs 自体の単体テスト（libs/**/*_test.cm の #[test] 関数を cm test で実行）
.PHONY: test-libs
test-libs:
	@echo "Running libs unit tests..."
	@chmod +x tests/libs/run.sh
	@tests/libs/run.sh

# サニタイザ（--sanitize）のE2Eテスト（native/wasm/jit）
.PHONY: test-sanitize
test-sanitize:
	@echo "Running sanitizer E2E tests..."
	@chmod +x tests/sanitize/run_tests.sh
	@tests/sanitize/run_tests.sh

# TypeScriptバックエンド（--target=ts）のE2Eテスト（型注釈生成・tsc型検査・実行）
.PHONY: test-ts
test-ts:
	@echo "Running TypeScript backend E2E tests..."
	@chmod +x tests/ts/run_tests.sh
	@tests/ts/run_tests.sh

# 全テスト実行（unit + integration）- 並列実行
.PHONY: test
test: test-unit test-regression test-interpreter-parallel test-llvm-parallel test-llvm-wasm-parallel test-js-parallel test-sv-parallel test-cm-test test-libs test-i18n test-sanitize test-ts
	@echo ""
	@echo "=========================================="
	@echo "✅ All tests completed!"
	@echo "  - Unit tests (C++)"
	@echo "  - Integration tests (C++)"
	@echo "  - Interpreter tests (parallel)"
	@echo "  - LLVM Native tests (parallel)"
	@echo "  - LLVM WASM tests (parallel)"
	@echo "  - JavaScript tests (parallel)"
	@echo "  - SystemVerilog tests (parallel)"
	@echo "  - cm test command E2E"
	@echo "=========================================="

.PHONY: test-lexer
test-lexer:
	@echo "Running Lexer tests..."
	@ctest --test-dir $(BUILD_DIR) -R "LexerTest" --output-on-failure

.PHONY: test-hir
test-hir:
	@echo "Running HIR Lowering tests..."
	@ctest --test-dir $(BUILD_DIR) -R "HirLoweringTest" --output-on-failure

.PHONY: test-mir
test-mir:
	@echo "Running MIR Lowering tests..."
	@ctest --test-dir $(BUILD_DIR) -R "MirLoweringTest" --output-on-failure

.PHONY: test-opt
test-opt:
	@echo "Running Optimization tests..."
	@ctest --test-dir $(BUILD_DIR) -R "MirOptimizationTest" --output-on-failure

# ========================================
# Integration Test Commands（マクロで自動生成）
# ========================================

# テストターゲット自動生成マクロ
# 引数: $(1)=バックエンド名, $(2)=表示名
define BACKEND_DEFAULT_TARGETS
.PHONY: test-$(1)
test-$(1):
	@echo "Running $(2) tests (O3)..."
	@OPT_LEVEL=3 tests/unified_test_runner.sh -b $(1)

.PHONY: test-$(1)-parallel
test-$(1)-parallel:
	@echo "Running $(2) tests (parallel, O3)..."
	@OPT_LEVEL=3 tests/unified_test_runner.sh -b $(1) -p
endef

# 最適化レベル別テスト自動生成マクロ
# 引数: $(1)=バックエンド名, $(2)=表示名, $(3)=最適化レベル(0-3)
define BACKEND_OPT_TARGETS
.PHONY: test-$(1)-o$(3)
test-$(1)-o$(3):
	@echo "Running $(2) tests (O$(3), serial)..."
	@OPT_LEVEL=$(3) tests/unified_test_runner.sh -b $(1)

.PHONY: test-$(1)-o$(3)-parallel
test-$(1)-o$(3)-parallel:
	@echo "Running $(2) tests (O$(3), parallel)..."
	@OPT_LEVEL=$(3) tests/unified_test_runner.sh -b $(1) -p
endef

# 全最適化レベルテスト集約マクロ
# 引数: $(1)=バックエンド名, $(2)=表示名
define BACKEND_ALL_OPTS_TARGET
.PHONY: test-$(1)-all-opts
test-$(1)-all-opts: test-$(1)-o0-parallel test-$(1)-o1-parallel test-$(1)-o2-parallel test-$(1)-o3-parallel
	@echo ""
	@echo "=========================================="
	@echo "✅ All $(2) optimization level tests completed!"
	@echo "=========================================="
endef

# バックエンド定義: 名前 表示名 ショートカット
# --- interpreter ---
$(eval $(call BACKEND_DEFAULT_TARGETS,interpreter,interpreter))
$(foreach o,0 1 2 3,$(eval $(call BACKEND_OPT_TARGETS,interpreter,interpreter,$(o))))
$(eval $(call BACKEND_ALL_OPTS_TARGET,interpreter,interpreter))

# --- jit ---
$(eval $(call BACKEND_DEFAULT_TARGETS,jit,JIT))
$(foreach o,0 1 2 3,$(eval $(call BACKEND_OPT_TARGETS,jit,JIT,$(o))))
$(eval $(call BACKEND_ALL_OPTS_TARGET,jit,JIT))

# --- llvm ---
$(eval $(call BACKEND_DEFAULT_TARGETS,llvm,LLVM native))
$(foreach o,0 1 2 3,$(eval $(call BACKEND_OPT_TARGETS,llvm,LLVM native,$(o))))
$(eval $(call BACKEND_ALL_OPTS_TARGET,llvm,LLVM native))

# --- llvm-wasm ---
$(eval $(call BACKEND_DEFAULT_TARGETS,llvm-wasm,LLVM WASM))
$(foreach o,0 1 2 3,$(eval $(call BACKEND_OPT_TARGETS,llvm-wasm,LLVM WASM,$(o))))
$(eval $(call BACKEND_ALL_OPTS_TARGET,llvm-wasm,LLVM WASM))

# --- js ---
$(eval $(call BACKEND_DEFAULT_TARGETS,js,JavaScript))
$(foreach o,0 1 2 3,$(eval $(call BACKEND_OPT_TARGETS,js,JavaScript,$(o))))
$(eval $(call BACKEND_ALL_OPTS_TARGET,js,JavaScript))

# --- sv (SystemVerilog) ---
$(eval $(call BACKEND_DEFAULT_TARGETS,sv,SystemVerilog))
$(foreach o,0 1 2 3,$(eval $(call BACKEND_OPT_TARGETS,sv,SystemVerilog,$(o))))
$(eval $(call BACKEND_ALL_OPTS_TARGET,sv,SystemVerilog))

# ========================================
# UEFI / Baremetal Test Commands
# ========================================

# UEFI コンパイルテスト
.PHONY: test-uefi
test-uefi:
	@echo "Running UEFI compile tests..."
	@OPT_LEVEL=2 tests/unified_test_runner.sh -b llvm-uefi -c uefi:uefi_compile

# ベアメタル コンパイルテスト
.PHONY: test-baremetal
test-baremetal:
	@echo "Running Baremetal compile tests..."
	@OPT_LEVEL=2 tests/unified_test_runner.sh -b llvm-baremetal -c "baremetal:baremetal baremetal:errors baremetal:allowed"

# ========================================
# Leanによる検証（make test には含めない）
# ========================================

# 検査の量（quick: PRで回す少量、full: 全量）、疑似乱数の種、最適化レベル、同時に動かす数
LEVEL ?= quick
SEED ?= 1
VERIFY_OPT ?= 0,3
VERIFY_JOBS ?= 4
VERIFY_WORK ?= .tmp/verify
# cmverify へそのまま渡す追加の指定（CIは --check-issues で、閉じたissueを指す既知の失敗を検出する）
VERIFY_FLAGS ?=
# 検証する項目の番号（空なら全て。例: ITEM=CM-OP-01,CM-OP-02）
ITEM ?=
# 検証する組（空なら分けない。例: SHARD=2/4 は、項目を4つの組に分けた2番目だけを検証する）
SHARD ?=
# 検証の全体の時間の上限（分。空なら上限は無い。過ぎたら残りを動かさず、報告を書いて失敗で終わる）
VERIFY_LIMIT ?=

.PHONY: verify-require-lake
verify-require-lake:
	@command -v lake >/dev/null 2>&1 || (echo "❌ lake がありません。scripts/ci/install_lean.sh でLeanを入れてください（詳しくは lean/README.md）" && exit 1)

# Leanの意味論の例の証明と、検証の仕組みのソースの規則の検査、前提の付いた定理の具体例の確認、証明の外部の検査
# 検証項目のモジュールの一覧（lean/CmVerify/Items/All.lean）は、ビルドの前に毎回作る
# 外部の検査（lake comparator と lake check）はLinuxでしか動かないので、他のOSでは、実行しなかったことを表示する（LEAN_GATE=require なら失敗にする）
.PHONY: verify-proofs
verify-proofs: verify-require-lake
	@scripts/lean/registry.sh
	@cd lean && lake build && ./.lake/build/bin/cmverify meta
	@scripts/lean/gate/axioms.sh
	@scripts/lean/gate/witness.sh
	@scripts/lean/gate/compare.sh
	@scripts/lean/gate/check.sh

# 構文解析の確認の対象から外すディレクトリ（リポジトリの直下からのパスの先頭。後ろに / を付ける）
# SystemVerilogのときだけの構文を使うソースがあり、共通の文法（docs/bnf/common/）では読めない（理由は docs/bnf/README.md）
BNF_SYNTAX_SKIP ?= tests/sv/ tests/regression/cases/sv/

# docs/bnf/ の文法の検査（書式と規則の参照、実装の予約語との照合、tests、libs、examples の .cm を字句に分け、構文解析できること）
# バックエンドの対応表（docs/design/backend_support_matrix.md）と、バックエンドの文法の @reject の照合も、ここで行う
# nativeで動かすテスト（tests/common と tests/llvm）を、nativeの文法（docs/bnf/native/source.bnf）で構文解析できることも、ここで確かめる
# 検証項目のモジュールを取り込まない実行ファイル（cmbnf）で動かすので、verify-proofs を待たずに動かせる（cm は使わない）
.PHONY: verify-bnf
verify-bnf: verify-require-lake
	@cd lean && lake build cmbnf +CmVerify.Bnf && ./.lake/build/bin/cmbnf check --root ../docs/bnf --src ../src \
		--corpus ../tests --corpus ../libs --corpus ../examples $(foreach p,$(BNF_SYNTAX_SKIP),--syntax-skip $(p)) \
		--matrix ../docs/design/backend_support_matrix.md

# 文法の選択肢ごとの最小のプログラムを、cm が構文エラーにしないことの確認（文法が、実装より広くないこと）
# 続けて、バックエンドの文法（docs/bnf/native/source.bnf）の @reject の選択肢を cm compile が診断を出して拒否し、ほかの選択肢を同じ診断で拒否しないことを確かめる
# 片方が失敗しても、もう片方を動かし、問題を全て出してから失敗で終わる
# ビルドはしない（cmbnf は make verify-bnf がビルドする。CIは、別のジョブでビルドしたものを使う）
.PHONY: verify-bnf-programs
verify-bnf-programs:
	@test -x lean/.lake/build/bin/cmbnf || (echo "❌ cmbnf がありません。先に make verify-bnf を実行してください" && exit 1)
	@test -x ./cm || (echo "❌ ./cm がありません。先に make build を実行してください" && exit 1)
	@cd lean || exit 1; status=0; \
		./.lake/build/bin/cmbnf programs --root ../docs/bnf --cm ../cm --work ../$(VERIFY_WORK)/bnf-programs --jobs $(VERIFY_JOBS) || status=1; \
		./.lake/build/bin/cmbnf source --root ../docs/bnf --src ../src --cm ../cm --work ../$(VERIFY_WORK)/bnf-source --jobs $(VERIFY_JOBS) || status=1; \
		exit $$status

# tests/common の .cm を cm が最適化なしで出力したLLVM IRが、出力の文法（docs/bnf/native/output.bnf）に合い、文法の形が全てIRに現れることの確認
# ビルドはしない（cmbnf は make verify-bnf がビルドする。CIは、別のジョブでビルドしたものを使う）
.PHONY: verify-bnf-output
verify-bnf-output:
	@test -x lean/.lake/build/bin/cmbnf || (echo "❌ cmbnf がありません。先に make verify-bnf を実行してください" && exit 1)
	@test -x ./cm || (echo "❌ ./cm がありません。先に make build を実行してください" && exit 1)
	@cd lean && ./.lake/build/bin/cmbnf output --root ../docs/bnf --cm ../cm --tests ../tests/common --work ../$(VERIFY_WORK)/bnf-output --jobs $(VERIFY_JOBS)

# nativeバックエンドの検証（全ての入力についての証明と、実行の照合）
.PHONY: verify-native
verify-native: verify-proofs
	@$(MAKE) --no-print-directory verify-native-run

# ビルドをせずに、nativeバックエンドの検証だけを動かす（CIは、別のジョブでビルドしたものを使う）
# 検証項目の一覧（lean/CmVerify/Items/All.lean）は、gitで管理していないので、ここでも作る（検証の仕組みのソースの検査が、取り込みをたどるのに使う）
.PHONY: verify-native-run
verify-native-run: verify-require-lake
	@test -x lean/.lake/build/bin/cmverify || (echo "❌ Leanのビルドの結果がありません。先に make verify-proofs を実行するか、ビルドもする make verify-native を使ってください" && exit 1)
	@test -x ./cm || (echo "❌ ./cm がありません。先に make build を実行してください" && exit 1)
	@scripts/lean/registry.sh
	@cd lean && ./.lake/build/bin/cmverify native --cm ../cm --work ../$(VERIFY_WORK)/native \
		--level $(LEVEL) --seed $(SEED) --opt $(VERIFY_OPT) --jobs $(VERIFY_JOBS) \
		$(if $(ITEM),--item $(ITEM),) $(if $(SHARD),--shard $(SHARD),) $(if $(VERIFY_LIMIT),--limit $(VERIFY_LIMIT),) $(VERIFY_FLAGS)

# BNFの検査と、検証できる全てのバックエンド（今はnativeだけ）
# verify-bnf-programs は、verify-bnf がビルドした cmbnf を使うので、make -j でも順に動くように、依存ではなくレシピで順に呼ぶ
.PHONY: verify
verify:
	@$(MAKE) --no-print-directory verify-bnf
	@$(MAKE) --no-print-directory verify-bnf-programs
	@$(MAKE) --no-print-directory verify-bnf-output
	@$(MAKE) --no-print-directory verify-native

# ========================================
# Test Suite Commands
# ========================================

# スイート別テスト自動生成マクロ
# 引数: $(1)=スイート名
define SUITE_TARGET
.PHONY: test-suite-$(1)
test-suite-$(1):
	@echo "Running $(1) suite tests..."
	@OPT_LEVEL=3 tests/unified_test_runner.sh -b jit -s $(1) -p
endef

$(foreach s,core syntax stdlib modules platform runtime,$(eval $(call SUITE_TARGET,$(s))))

# すべてのLLVMテストを実行
.PHONY: test-llvm-all
test-llvm-all: test-llvm test-llvm-wasm
	@echo ""
	@echo "=========================================="
	@echo "✅ All LLVM tests completed!"
	@echo "=========================================="

# すべての最適化レベルでテスト
.PHONY: test-all-opts
test-all-opts: test-interpreter-all-opts test-llvm-all-opts test-llvm-wasm-all-opts test-js-all-opts
	@echo ""
	@echo "=========================================="
	@echo "✅ All optimization level tests completed!"
	@echo "  - Interpreter: O0-O3"
	@echo "  - LLVM Native: O0-O3"
	@echo "  - LLVM WASM: O0-O3"
	@echo "  - JavaScript: O0-O3"
	@echo "=========================================="

# すべてのテストを実行（並列）
.PHONY: test-all-parallel
test-all-parallel:
	@echo "Running all tests in parallel..."
	@OPT_LEVEL=3 tests/unified_test_runner.sh -b interpreter -p
	@OPT_LEVEL=3 tests/unified_test_runner.sh -b llvm -p
	@OPT_LEVEL=3 tests/unified_test_runner.sh -b llvm-wasm -p
	@OPT_LEVEL=3 tests/unified_test_runner.sh -b js -p
	@echo ""
	@echo "=========================================="
	@echo "✅ All parallel tests completed!"
	@echo "=========================================="

# キャッシュ無効テスト（並列）
.PHONY: tipnc tlpnc twpnc tjpnc test-all-parallel-nc
tipnc: build  ## インタプリタ（パラレル、キャッシュ無効）
	@OPT_LEVEL=3 tests/unified_test_runner.sh -b interpreter -p

tlpnc: build  ## LLVM（パラレル、キャッシュ無効）
	@OPT_LEVEL=3 tests/unified_test_runner.sh -b llvm -p

twpnc: build  ## WASM（パラレル、キャッシュ無効）
	@OPT_LEVEL=3 tests/unified_test_runner.sh -b llvm-wasm -p

tjpnc: build  ## JavaScript（パラレル、キャッシュ無効）
	@OPT_LEVEL=3 tests/unified_test_runner.sh -b js -p

test-all-parallel-nc: build  ## 全バックエンド（パラレル、キャッシュ無効）
	@echo "Running all tests in parallel (no cache)..."
	@OPT_LEVEL=3 tests/unified_test_runner.sh -b interpreter -p
	@OPT_LEVEL=3 tests/unified_test_runner.sh -b llvm -p
	@OPT_LEVEL=3 tests/unified_test_runner.sh -b llvm-wasm -p
	@OPT_LEVEL=3 tests/unified_test_runner.sh -b js -p
	@echo ""
	@echo "=========================================="
	@echo "✅ All parallel tests (no cache) completed!"
	@echo "=========================================="

# すべてのテストを実行（testのエイリアス）
.PHONY: test-all
test-all: test

# ========================================
# Run Commands
# ========================================

# デフォルトファイル設定
FILE ?=

.PHONY: run
run:
	@if [ -z "$(FILE)" ]; then \
		echo "Usage: make run FILE=<file.cm>"; \
		exit 1; \
	fi
	@$(CM) run $(FILE)

.PHONY: run-debug
run-debug:
	@if [ -z "$(FILE)" ]; then \
		echo "Usage: make run-debug FILE=<file.cm>"; \
		exit 1; \
	fi
	@$(CM) run $(FILE) --debug

# ========================================
# Linter Test Commands
# ========================================

.PHONY: test-lint
test-lint:
	@echo "Running Linter tests..."
	@chmod +x tests/linter/scripts/run_tests.sh
	@tests/linter/scripts/run_tests.sh

.PHONY: tli
tli: test-lint

# ========================================
# Development Commands
# ========================================

.PHONY: format
format:
	@echo "Formatting C++ code..."
	@find src tests -type f \( -name "*.cpp" -o -name "*.hpp" -o -name "*.h" \) \
		-exec clang-format -i -style=file {} \;
	@echo "Formatting Cm code..."
	@find tests/common libs -type f -name "*.cm" -exec ./cm fmt -q {} \;
	@echo "✅ Format complete!"

.PHONY: format-check
format-check:
	@echo "Checking code formatting..."
	@# CIと同じスクリプトで検査する（find -exec ... \; は違反があっても終了コード0になるため使わない）
	@scripts/ci/check_cpp_format.sh 2>&1 && \
		echo "✅ C++ format check passed!" || \
		(echo "❌ C++ format check failed! Run 'make format' to fix." && exit 1)
	@echo "Checking Cm code formatting..."
	@test -x ./cm || (echo "❌ ./cm がありません。先に make build を実行してください" && exit 1)
	@scripts/ci/check_cm_format.sh && \
		echo "✅ Cm format check passed!" || \
		(echo "❌ Cm format check failed! Run 'make format' to fix." && exit 1)

.PHONY: layer-deps-check
layer-deps-check:
	@echo "Checking layer dependencies..."
	@python3 scripts/check_layer_deps.py

.PHONY: builtin-sig-check
builtin-sig-check:
	@echo "Checking builtin signatures..."
	@python3 scripts/check_builtin_signatures.py

.PHONY: lint
lint: format-check layer-deps-check builtin-sig-check

# ========================================
# Quick Shortcuts（マクロで自動生成）
# ========================================

# 基本ショートカット
.PHONY: b
b: build

.PHONY: t
t: test

.PHONY: tu
tu: test-unit

.PHONY: ti
tr: test-regression
ti: test-regression

.PHONY: ta
ta: test-all

.PHONY: tap
tap: test-all-parallel

.PHONY: tao
tao: test-all-opts

.PHONY: c
c: clean

# バックエンド別ショートカット自動生成マクロ
# 引数: $(1)=ショートカットプレフィクス, $(2)=バックエンド名
define SHORTCUT_TEMPLATE
.PHONY: $(1)
$(1): test-$(2)

.PHONY: $(1)p
$(1)p: test-$(2)-parallel

.PHONY: $(1)0
$(1)0: test-$(2)-o0

.PHONY: $(1)1
$(1)1: test-$(2)-o1

.PHONY: $(1)2
$(1)2: test-$(2)-o2

.PHONY: $(1)3
$(1)3: test-$(2)-o3

.PHONY: $(1)p0
$(1)p0: test-$(2)-o0-parallel

.PHONY: $(1)p1
$(1)p1: test-$(2)-o1-parallel

.PHONY: $(1)p2
$(1)p2: test-$(2)-o2-parallel

.PHONY: $(1)p3
$(1)p3: test-$(2)-o3-parallel
endef

# ショートカット生成
$(eval $(call SHORTCUT_TEMPLATE,ti,interpreter))
$(eval $(call SHORTCUT_TEMPLATE,tjit,jit))
$(eval $(call SHORTCUT_TEMPLATE,tl,llvm))
$(eval $(call SHORTCUT_TEMPLATE,tw,llvm-wasm))
$(eval $(call SHORTCUT_TEMPLATE,tj,js))
$(eval $(call SHORTCUT_TEMPLATE,tsv,sv))

# LLVM集約ショートカット
.PHONY: tla
tla: test-llvm-all

# Baremetal/UEFI ショートカット
.PHONY: tb
tb: test-baremetal

# （tu は test-unit のショートカットのため、UEFIは tuf を使う）
.PHONY: tuf
tuf: test-uefi

.PHONY: tbu
tbu: test-baremetal test-uefi

# ========================================
# Benchmark Commands
# ========================================

# Run all benchmarks (compare with Python, C++, Rust)
.PHONY: bench
bench:
	@echo "=========================================="
	@echo "   Running Cm Language Benchmarks"
	@echo "=========================================="
	@chmod +x tests/benchmarks/run_individual_benchmarks.sh
	@cd tests/benchmarks && ./run_individual_benchmarks.sh

# Quick benchmark (prime numbers only)
.PHONY: bench-prime
bench-prime:
	@echo "Running prime number benchmark..."
	@./cm compile -O3 tests/benchmarks/cm/01_prime.cm -o /tmp/bench_prime
	@time /tmp/bench_prime

# Quick benchmark (fibonacci recursive)
.PHONY: bench-fib
bench-fib:
	@echo "Running fibonacci recursive benchmark..."
	@./cm compile -O3 tests/benchmarks/cm/02_fibonacci_recursive.cm -o /tmp/bench_fib
	@time /tmp/bench_fib

# Quick benchmark (array sort)
.PHONY: bench-sort
bench-sort:
	@echo "Running array sort benchmark..."
	@./cm compile -O3 tests/benchmarks/cm/04_array_sort.cm -o /tmp/bench_sort
	@time /tmp/bench_sort

# Quick benchmark (matrix multiply)
.PHONY: bench-matrix
bench-matrix:
	@echo "Running matrix multiply benchmark..."
	@./cm compile -O3 tests/benchmarks/cm/05_matrix_multiply.cm -o /tmp/bench_matrix
	@time /tmp/bench_matrix

# Run JIT benchmarks (faster than interpreter)
.PHONY: bench-jit
bench-jit:
	@echo "Running JIT benchmarks..."
	@for file in tests/benchmarks/cm/*.cm; do \
		echo "Running $$file..."; \
		time ./cm run --jit $$file; \
		echo ""; \
	done

# Run interpreter benchmarks (slower, for comparison)
.PHONY: bench-interpreter
bench-interpreter:
	@echo "Running interpreter benchmarks..."
	@for file in tests/benchmarks/cm/*.cm; do \
		echo "Running $$file..."; \
		time ./cm run $$file; \
		echo ""; \
	done

# Clean benchmark results
.PHONY: bench-clean
bench-clean:
	@echo "Cleaning benchmark files..."
	@rm -rf tests/benchmarks/results/*
	@rm -f tests/benchmarks/cm/*_native
	@rm -f tests/benchmarks/cpp/01_prime
	@rm -f tests/benchmarks/cpp/02_fibonacci_recursive
	@rm -f tests/benchmarks/cpp/03_fibonacci_iterative
	@rm -f tests/benchmarks/cpp/04_array_sort
	@rm -f tests/benchmarks/cpp/05_matrix_multiply
	@rm -f tests/benchmarks/cpp/*.o
	@rm -f tests/benchmarks/cpp/cpp_results.txt
	@rm -f tests/benchmarks/python/*.pyc
	@rm -rf tests/benchmarks/python/__pycache__
	@rm -f tests/benchmarks/python/python_results.txt
	@if [ -d tests/benchmarks/rust ]; then cd tests/benchmarks/rust && cargo clean 2>/dev/null || true; fi
	@rm -f tests/benchmarks/rust/rust_results.txt
	@rm -f /tmp/bench_*
	@echo "✅ Benchmark cleanup complete!"

# ========================================
# Standard Library Test Commands
# ========================================

# std::asm テスト
.PHONY: test-std-asm-basic
test-std-asm-basic:
	@echo "Running std::asm/basic tests..."
	@mkdir -p .tmp
	@$(CM) run tests/std/asm/basic.cm > .tmp/asm_basic.out 2>&1 || true
	@diff -u tests/std/asm/basic.expect .tmp/asm_basic.out && echo "✅ asm/basic passed!" || echo "❌ asm/basic failed!"

.PHONY: test-std-asm
test-std-asm: test-std-asm-basic
	@echo ""
	@echo "=========================================="
	@echo "✅ All std::asm tests completed!"
	@echo "=========================================="

# すべてのstdライブラリテストを実行
.PHONY: test-std
test-std: test-std-asm
	@echo ""
	@echo "=========================================="
	@echo "✅ All std library tests completed!"
	@echo "=========================================="

# Shortcuts
.PHONY: ts
ts: test-std

# ========================================
# Security Check Commands
# ========================================

# ローカルパス情報チェック（コミット前に必ず実行）
# 注: .agent/workflows/ は例示コードを含むため除外
.PHONY: security-check
security-check:
	@echo "🔒 Checking for local path information..."
	@if grep -rn "/Users/[a-zA-Z]\|/home/[a-zA-Z]\|C:\\\\Users\\\\" docs/ --include="*.md" --include="*.txt" --include="*.yaml" 2>/dev/null | grep -v "^.agent/workflows"; then \
		echo ""; \
		echo "❌ ERROR: Local path information found!"; \
		echo "   Please remove all absolute paths before committing."; \
		echo "   Use: find docs -type f -name '*.md' -exec sed -i '' 's|/Users/username/path/||g' {} \\;"; \
		exit 1; \
	else \
		echo "✅ No local path information found."; \
	fi

# プレコミットチェック
.PHONY: pre-commit
pre-commit: format-check security-check
	@echo ""
	@echo "✅ Pre-commit checks passed!"

.PHONY: sc
sc: security-check

.PHONY: pc
pc: pre-commit
