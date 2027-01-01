#pragma once

#include "emitter.hpp"
#include "internal/codegen/js/flow/control.hpp"
#include "internal/mir/nodes.hpp"

#include <fstream>
#include <set>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace cm::codegen::js {

// JavaScript コード生成オプション
struct JSCodeGenOptions {
    std::string outputFile = "output.js";
    bool generateHTML = false;  // HTMLラッパーを生成
    bool minify = false;        // コードを圧縮
    bool sourceMap = false;     // ソースマップを生成
    bool verbose = false;       // 詳細出力
    bool useStrictMode = true;  // "use strict" を追加
    bool esModule = false;      // ES モジュール形式で出力
    bool emitTypeScript = false;  // TypeScript出力（--target=ts）: 型注釈とstruct interfaceを付与
    int indentSpaces = 4;  // インデント幅
};

// JavaScript コードジェネレータ
class JSCodeGen {
   public:
    explicit JSCodeGen(const JSCodeGenOptions& options = {});

    // MIRプログラムからJavaScriptを生成
    void compile(const mir::MirProgram& program);

    // 生成されたJavaScriptコードを取得
    std::string getGeneratedCode() const { return emitter_.getCode(); }

   private:
    JSCodeGenOptions options_;
    JSEmitter emitter_;

    // 型情報キャッシュ
    std::unordered_map<std::string, const mir::MirStruct*> struct_map_;

    // 関数情報キャッシュ（クロージャキャプチャ用）
    std::unordered_map<std::string, const mir::MirFunction*> function_map_;

    // 生成済み関数名
    std::unordered_set<std::string> generated_functions_;

    // static変数: 関数名_変数名 -> 初期値
    std::unordered_map<std::string, std::string> static_vars_;

    // グローバル変数の一意id（L1: sanitizeIdentifierの多対一縮退による衝突を宣言順の連番で防ぐ）
    std::unordered_map<std::string, size_t> global_name_ids_;

    // グローバル変数の一意なJS識別子を返す（宣言・参照の両方がこの命名を共有する）
    std::string globalVarName(const std::string& name);

    // インターフェース名のセット（型のチェック用）
    std::unordered_set<std::string> interface_names_;

    // enum定義（ペイロード付きenumのゼロ値をタグ付き表現で作るために参照する。compile中のみ有効）
    const std::vector<mir::MirEnumPtr>* enum_defs_ = nullptr;

    // 使用されたランタイムヘルパー
    std::unordered_set<std::string> used_runtime_helpers_;
    std::unordered_set<mir::LocalId> current_used_locals_;
    std::unordered_map<mir::LocalId, size_t> current_use_counts_;
    std::unordered_set<mir::LocalId> current_noninline_locals_;
    std::unordered_set<mir::LocalId> inline_candidates_;
    std::unordered_map<mir::LocalId, std::string> inline_values_;
    std::unordered_set<mir::LocalId> declare_on_assign_;
    std::unordered_set<mir::LocalId> declared_locals_;

    // ポインタ使用バリデーション（malloc/free/void*検出）
    bool validatePointerUsage(const mir::MirProgram& program);

    // プリアンブル（ヘルパー関数など）
    void emitPreamble();
    void emitImports(const mir::MirProgram& program);
    void emitPostamble(const mir::MirProgram& program);

    // static変数の収集と出力
    void collectStaticVars(const mir::MirProgram& program);
    void emitStaticVars();

    // グローバル変数のモジュールレベル宣言（全関数から共有参照される）
    void emitGlobalVars(const mir::MirProgram& program);

    // vtable生成（インターフェースディスパッチ用）
    void emitVTables(const mir::MirProgram& program);

    // 構造体
    void emitStruct(const mir::MirStruct& st);

    // TypeScript出力用: Cm型をTypeScriptの型注釈へ写像する（emitTypeScript有効時のみ使用）
    std::string tsType(const hir::Type* type) const;
    // ": <型>" を返す（型がnullや未対応なら空文字列。JS出力時は常に空）
    std::string tsAnnotation(const hir::Type* type) const;
    // struct → export interface 宣言を出力する（TypeScript出力時のみ）
    void emitStructInterface(const mir::MirStruct& st);

    // 関数
    void emitFunction(const mir::MirFunction& func, const mir::MirProgram& program);
    void emitFunctionSignature(const mir::MirFunction& func);
    void emitFunctionBody(const mir::MirFunction& func, const mir::MirProgram& program);
    // 固定長配列の仮引数を関数入口で値コピーへ差し替える（呼び出し元の配列と共有しない値渡しの保証）
    void emitFixedArrayParamCopies(const mir::MirFunction& func);
    void expandRuntimeHelperDependencies(std::unordered_set<std::string>& used) const;
    void collectUsedLocals(const mir::MirFunction& func,
                           std::unordered_set<mir::LocalId>& used) const;
    void collectUsedLocalsInOperand(const mir::MirOperand& operand,
                                    std::unordered_set<mir::LocalId>& used) const;
    void collectUsedLocalsInPlace(const mir::MirPlace& place,
                                  std::unordered_set<mir::LocalId>& used) const;
    void collectUsedLocalsInRvalue(const mir::MirRvalue& rvalue,
                                   std::unordered_set<mir::LocalId>& used) const;
    void collectUsedLocalsInTerminator(const mir::MirTerminator& term,
                                       std::unordered_set<mir::LocalId>& used) const;
    bool isLocalUsed(mir::LocalId local) const;
    bool isVoidReturn(const mir::MirFunction& func) const;
    bool hasReturnLocalWrite(const mir::MirFunction& func) const;
    void collectUseCounts(const mir::MirFunction& func);
    void collectDeclareOnAssign(const mir::MirFunction& func);
    bool isInlineableRvalue(const mir::MirRvalue& rvalue) const;
    void collectInlineCandidates(const mir::MirFunction& func);
    void precomputeInlineValues(const mir::MirFunction& func);
    bool tryEmitObjectLiteralReturn(const mir::MirFunction& func);
    bool tryEmitCssReturn(const mir::MirFunction& func);

    // 基本ブロック
    void emitBasicBlock(const mir::BasicBlock& block, const mir::MirFunction& func,
                        const mir::MirProgram& program);

    // 線形フロー用の基本ブロック出力（switch/dispatchなし）
    void emitLinearBlock(const mir::BasicBlock& block, const mir::MirFunction& func,
                         const mir::MirProgram& program);
    void emitLinearTerminator(const mir::MirTerminator& term, const mir::MirFunction& func,
                              const mir::MirProgram& program);

    // 構造化制御フロー用（ループ/if-else生成）
    void emitStructuredFlow(const mir::MirFunction& func, const mir::MirProgram& program,
                            const ControlFlowAnalyzer& cfAnalyzer);
    void emitLoopBlock(mir::BlockId headerBlock, const mir::MirFunction& func,
                       const mir::MirProgram& program, const ControlFlowAnalyzer& cfAnalyzer,
                       std::set<mir::BlockId>& emittedBlocks);
    void emitIfElseBlock(const mir::BasicBlock& block, const mir::MirFunction& func,
                         const mir::MirProgram& program, const ControlFlowAnalyzer& cfAnalyzer,
                         std::set<mir::BlockId>& emittedBlocks);
    void emitBlockStatements(const mir::BasicBlock& block, const mir::MirFunction& func);

    // 文
    void emitStatement(const mir::MirStatement& stmt, const mir::MirFunction& func);

    // 終端命令
    void emitTerminator(const mir::MirTerminator& term, const mir::MirFunction& func,
                        const mir::MirProgram& program);

    // 式
    std::string emitRvalue(const mir::MirRvalue& rvalue, const mir::MirFunction& func);
    std::string emitOperand(const mir::MirOperand& operand, const mir::MirFunction& func);
    std::string emitOperandWithClone(const mir::MirOperand& operand, const mir::MirFunction& func);
    std::string emitLambdaRef(const std::string& funcName, const mir::MirFunction& func,
                              const std::vector<mir::LocalId>& capturedLocals);
    std::string emitPlace(const mir::MirPlace& place, const mir::MirFunction& func);
    // 参照（&place）の基底式: 最後の射影の手前までを辿った式を返し、base_typeにその位置の型を設定する（最後の射影は呼び出し側がキー・添字にする）
    std::string emitRefBase(const mir::MirPlace& place, const mir::MirFunction& func,
                            hir::TypePtr& base_type);
    // 添字ローカルの式（インライン化された値があればそれを使う）
    std::string emitIndexLocal(mir::LocalId index_local, const mir::MirFunction& func);
    std::string emitConstant(const mir::MirConstant& constant);

    // 型解決ヘルパー
    hir::TypePtr getPlaceType(const mir::MirPlace& place, const mir::MirFunction& func);
    hir::TypePtr getOperandType(const mir::MirOperand& operand, const mir::MirFunction& func);
    // 書式化関数へ渡す浮動小数の値を静的型でタグ付けする（float系は{__f32: v}、double系は{__f64: v}）
    std::string tagFormatFloatArg(const mir::MirOperand& arg, const mir::MirFunction& func,
                                  const std::string& argStr);

    // 構造体の実引数を値渡しとしてクローンすべきか（H3: LLVM系との値セマンティクス統一）。
    // implメソッドのself（__入り関数の第1引数）と仮想ディスパッチのレシーバは
    // 参照渡しで変更を伝搬させるため対象外
    bool structArgNeedsClone(const mir::MirOperand& arg, size_t argIndex,
                             const std::string& funcName, bool isVirtual,
                             const mir::MirFunction& func);

    // 演算子
    std::string emitBinaryOp(mir::MirBinaryOp op);
    std::string emitUnaryOp(mir::MirUnaryOp op);
    // 単項演算の式を組み立てる（整数のNeg/BitNotは被演算子の型幅で2の補数ラップする）
    std::string emitUnaryExpr(mir::MirUnaryOp op, const std::string& operand,
                              const hir::TypePtr& operand_type);

    // ヘルパー: ローカル変数名を生成（IDサフィックス付き）
    std::string getLocalVarName(const mir::MirFunction& func, mir::LocalId localId);

    // ヘルパー: static変数かどうかをチェック
    bool isStaticVar(const mir::MirFunction& func, mir::LocalId localId);

    // ヘルパー: static変数のグローバル名を取得
    std::string getStaticVarName(const mir::MirFunction& func, mir::LocalId localId);

    // ヘルパー: CSS構造体判定とフィールド名変換
    bool isCssStruct(const std::string& struct_name) const;
    // 関数型フィールドを持つ構造体は外部JSオブジェクト（メソッド束縛）を表すため、
    // 代入時の深いクローン（__cm_clone）を避けて参照コピーにする。
    // クローンするとプロトタイプ上のメソッドが失われ this 束縛も壊れる（例: http.Server の listen）。
    bool structIsForeignObject(const std::string& struct_name) const;
    std::string toKebabCase(const std::string& name) const;
    std::string formatStructFieldKey(const mir::MirStruct& st, const std::string& field_name) const;
    std::string mapExternJsName(const std::string& name) const;
    std::unordered_set<std::string> collectUsedRuntimeHelpers(const std::string& code) const;

    // 構造体のデフォルト値生成（ネストフィールド対応）
    std::string getStructDefaultValue(const hir::Type& type) const;

    // スライス要素のゼロ値式（範囲外の要素ポインタが指す代替要素に使う）。
    // ユニオンとペイロード付きenumはLLVM系のゼロ埋めメモリ（タグ0の変種・ペイロード0）と同じ値をタグ付き表現で作る
    std::string sliceElemZeroValue(const hir::TypePtr& type) const;

    // 要素ポインタ取得（cm_slice_elem_ptr_for_load / cm_slice_elem_ptr_for_store）の第3引数（静的な要素サイズ）を、宛先の要素型のゼロ値を作るサンクへ置き換える
    void attachSliceElemZeroThunk(const std::string& funcName,
                                  const mir::MirTerminator::CallData& data,
                                  const mir::MirFunction& func,
                                  std::vector<std::string>& args) const;

    // 構造体型からMirStruct定義を解決する（名前直引き→ジェネリックは$正準キーで再検索）
    const mir::MirStruct* findStructDef(const hir::Type& type) const;

    // インターフェース値（{data, vtable}のfatオブジェクト）の型か。HIRはinterface型をStructとして報告することがあるため名前でも判定する
    bool isInterfaceValueType(const hir::TypePtr& type) const;
    // 値として（ポインタ・スライスを介さずに）インターフェース値を含む型か（固定長配列の要素・構造体フィールドを再帰で辿る）
    bool typeHoldsInterfaceValue(const hir::TypePtr& type,
                                 std::unordered_set<std::string>& visiting) const;

    // 構造体コピーの型駆動ヘルパー: スライスは参照共有・固定長配列は深複製・ネスト構造体は専用ヘルパーへ再帰・インターフェース値はdataを共有する浅いコピー
    std::string structCopyHelperName(const mir::MirStruct& st) const;
    std::string structCopyExprFor(const hir::TypePtr& type, const std::string& expr,
                                  std::vector<const mir::MirStruct*>* discover = nullptr,
                                  std::unordered_set<std::string>* seen = nullptr) const;
    std::string buildStructCopyHelpers() const;
    // 集約値を格納先（スライス要素・ユニオンのペイロード・interfaceのbox）へ値コピーする式（ネイティブのmemcpy格納に相当）。
    // interface値（fat pointer）と外部JSオブジェクトは参照のまま、それ以外はstructCopyExprForの型駆動コピーに委ねる
    std::string storedValueCopyExpr(const hir::TypePtr& type, const std::string& expr) const;
    // スライスへの集約格納ビルトイン（cm_slice_push_blob / cm_slice_push_slice）の値引数を格納する値の式へ変換する。
    // 対象外の呼び出しはargStrをそのまま返す
    std::string sliceStoreValueExpr(const std::string& funcName, const mir::MirOperand& arg,
                                    const std::string& argStr, const mir::MirFunction& func);

    // ユニオンtypedef名（IU等）を実体のユニオン型へ解決する（変種を引けない名前のままではタグ計算が-1になる）。
    // 既に変種を持つ型・typedefでない型はそのまま返す
    hir::TypePtr resolveUnionAlias(const hir::TypePtr& type) const;

    // typedef定義（MirProgram::typedef_defsのコピー。resolveUnionAliasが参照する）
    std::unordered_map<std::string, hir::TypePtr> typedef_map_;

    // アドレス取得されるローカル変数のセット（ボクシング必要）
    std::unordered_set<mir::LocalId> boxed_locals_;

    // implメソッドのself引数ソース: クローン不要な構造体ローカル
    // impl呼出し時にselfの変更を元変数に反映するため、__cm_cloneをスキップする
    std::unordered_set<mir::LocalId> impl_self_sources_;
    void collectImplSelfSources(const mir::MirFunction& func);
};

}  // namespace cm::codegen::js
