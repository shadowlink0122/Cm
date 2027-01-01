#pragma once

#include "context.hpp"
#include "internal/mir/nodes.hpp"
#include "internal/mir/splitter.hpp"

#include <llvm/IR/BasicBlock.h>
#include <llvm/IR/Function.h>
#include <llvm/IR/Value.h>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace cm::codegen::llvm_backend {

/// 利用者のコードが原因でコード生成を続けられないことを示す例外。
/// 関数の変換を監視する処理は std::runtime_error を無限ループの検出として報告するため、それとは別の型にして、メッセージをそのまま利用者へ示す
class CodegenSourceError : public std::logic_error {
   public:
    using std::logic_error::logic_error;
};

/// MIR → LLVM IR 変換器
class MIRToLLVM {
   private:
    LLVMContext& ctx;
    llvm::Module* module;
    llvm::IRBuilder<>* builder;

    // 現在の関数コンテキスト
    llvm::Function* currentFunction = nullptr;
    const mir::MirFunction* currentMIRFunction = nullptr;

    // ローカル変数マッピング
    std::unordered_map<mir::LocalId, llvm::Value*> locals;

    // allocaされた変数のセット（SSA代入で上書きされないようにする）
    std::unordered_set<mir::LocalId> allocatedLocals;

    // ASM入出力operandで参照される変数のセット（volatile store/loadの対象）
    // BUG修正(v0.14.2): 以前はallocatedLocals全体をvolatile化していたが、ASM参照変数のみに限定してコードサイズ爆発を防止
    std::unordered_set<mir::LocalId> asmReferencedLocals;

    // cm_slice_get_element_ptrの戻り値（要素スロットの実アドレス）を保持するinterfaceポインタ型一時のセット。
    // convertTypeは*Interfaceをfat pointer値型へマップするため、この一時だけはDeref投影を恒等ではなく実デリファレンスとして扱い、スライス実体への読み書きを要素アドレス経由で行う
    std::unordered_set<mir::LocalId> ifaceElemPtrLocals;

    // 基本ブロックマッピング
    std::unordered_map<mir::BlockId, llvm::BasicBlock*> blocks;

    // グローバル変数/関数マッピング
    std::unordered_map<std::string, llvm::GlobalVariable*> globals;
    // プログラムの関数のLLVM関数。キーはMIRの関数名で、LLVMのシンボル名と一致する
    // 同じ名前のMIRの関数が複数ある場合は先に現れたものを登録し、仮引数か戻り値の型が食い違えば宣言の時点で止める（registerFunctionName）
    std::unordered_map<std::string, llvm::Function*> functions;

    // 長さヘッダ付き文字列リテラルを発行し、データ先頭（+16）ポインタを返す（H9第4段）。
    // {u32 magic, u32 len, u32 magic2, u32 reserved, [N+1 x i8]} のグローバル定数として配置し、
    // ランタイムのcm_string_byte_lenがリテラルでもO(1)で長さを取得できるようにする
    llvm::Constant* createHeaderedStringLiteral(const std::string& str);

    // グローバル変数マッピング（MirGlobalVar名 -> LLVM GlobalVariable）
    std::unordered_map<std::string, llvm::GlobalVariable*> globalVariables;

    // グローバル変数の定義と初期値（translate/global.cpp）。
    // 定義を生成してglobalVariablesへ登録する（初期値はスカラのinit_valueかゼロ。静的な初期値は全変数の生成後にapplyStaticInitで設定する）
    llvm::GlobalVariable* defineGlobalVariable(const mir::MirGlobalVar& gv,
                                               llvm::GlobalValue::LinkageTypes linkage);
    // 他モジュールが定義を持つグローバル変数の宣言（初期化子なし）を生成してglobalVariablesへ登録する
    llvm::GlobalVariable* declareExternGlobalVariable(const mir::MirGlobalVar& gv);
    // MIR loweringが評価した静的な初期値（MirGlobalVar::static_init）をinitializerへ設定する
    void applyStaticInit(const mir::MirGlobalVar& gv);
    // 静的な初期値をLLVMの型の定数へ変換する（型と食い違う値は内部エラーとして例外を送出し、黙ってゼロにしない）
    llvm::Constant* convertStaticInit(const mir::MirStaticInit& init, llvm::Type* type,
                                      const std::string& global_name);
    // スカラのinit_valueをLLVMの型の定数へ変換する（変換できない値はnullptrでゼロ初期化になる）
    llvm::Constant* convertGlobalInitValue(const mir::MirGlobalVar& gv, llvm::Type* type);

    // static変数マッピング（関数名_変数名 -> グローバル変数）
    std::unordered_map<std::string, llvm::GlobalVariable*> staticVariables;

    // 構造体型キャッシュ
    std::unordered_map<std::string, llvm::StructType*> structTypes;
    // typedef定義マップ（名前→解決済み型）: MirProgramから取得
    std::unordered_map<std::string, hir::TypePtr> typedefDefs;
    std::unordered_map<std::string, const mir::MirStruct*> structDefs;

    // enum型キャッシュ（Tagged Union対応）
    std::unordered_map<std::string, const mir::MirEnum*> enumDefs;
    std::unordered_map<std::string, llvm::StructType*> enumTypes;  // Tagged Union構造体型

    // インターフェース関連
    std::unordered_set<std::string> interfaceNames;
    std::unordered_map<std::string, llvm::StructType*> interfaceTypes;  // fat pointer型
    std::unordered_map<std::string, llvm::GlobalVariable*>
        vtableGlobals;  // type_interface -> vtable
    const mir::MirProgram* currentProgram = nullptr;

    // モジュール分割コンパイル時の全関数参照リスト
    // declareExternalFunctionでcurrentProgramがNULLの場合に使用
    std::vector<const mir::MirFunction*> allModuleFunctions;

    // ターゲット情報キャッシュ
    bool isWasmTarget = false;  // WASMターゲットかどうか（境界チェックで使用）
    bool isUefiTarget = false;  // UEFIターゲットかどうか（Win64 ABI適用に使用）
    bool isHostedTarget = false;  // OSホスト上のnative/jitか（mainのargc/argv受け取りに使用）

   public:
    /// コンストラクタ
    explicit MIRToLLVM(LLVMContext& context)
        : ctx(context), module(&context.getModule()), builder(&context.getBuilder()) {}

    /// MIRプログラム全体を変換
    void convert(const mir::MirProgram& program);

    /// モジュール単位での変換（差分コンパイル用）
    /// ModuleProgramのextern関数はdeclareのみ、自モジュール関数は完全変換
    void convert(const mir::ModuleProgram& module);

    /// 型変換（公開：関数シグネチャ生成で使用）
    llvm::Type* convertType(const hir::TypePtr& type);

    /// ポインタ演算の要素サイズをDataLayoutから計算する（typeはポインタが指す先の型）
    int64_t getElementAllocSize(const hir::TypePtr& type);

   private:
    /// 関数シグネチャ変換
    llvm::Function* convertFunctionSignature(const mir::MirFunction& func);

    /// C ABIの境界でint未満の整数を拡張する属性を関数へ付ける（translate/signature.cpp）。
    /// extern宣言は仮引数（呼び出す側のCmが拡張する）、本体を持つCmの関数は戻り値（返す側のCmが拡張する）が対象
    /// returnsFromAsmは関数のアセンブリがret命令で直接戻ることを表し、その場合は戻り値へ付けない
    void applyNarrowIntAbi(llvm::Function* llvmFunc, const mir::MirFunction& func,
                           bool returnsFromAsm = false);

    /// 型（typedefは解決する）に対応するC ABIの拡張属性（abi/extension.hpp の narrowIntExtension）
    llvm::Attribute::AttrKind narrowIntExtensionOf(const hir::TypePtr& type) const;

    /// 直接呼び出しの呼び出し先を、MIRの関数名（LLVMのシンボル名）の完全一致で1つに決める（terminator/invoke.cpp）。
    /// 実引数の数が仮引数と合わないCmの関数は、別の関数へ差し替えずに診断を出して止める
    llvm::Function* resolveDirectCallee(const std::string& funcName,
                                        const mir::MirTerminator::CallData& callData,
                                        const std::vector<llvm::Value*>& args);

    /// 関数を宣言するループで関数名を登録する（translate/signature.cpp）。最初に現れた名前ならtrueを返す。
    /// 同じ名前の2つ目以降の関数は宣言も本体も作らないため、仮引数か戻り値の型が最初の関数と食い違う場合（引数の数が同じコンストラクタの多重定義等）は、呼び出しを別の関数へ黙って向けないよう関数名を示す内部エラーで止める
    bool registerFunctionName(std::unordered_map<std::string, const mir::MirFunction*>& firstByName,
                              const mir::MirFunction& func) const;

    /// MIRの関数のシグネチャの表記（例: `(*R, int) -> void`。typedefは解決する）。同じ名前の関数の比較と診断に使う
    std::string signatureText(const mir::MirFunction& func) const;

    /// 関数変換
    void convertFunction(const mir::MirFunction& func);
    // 本体が__asm__だけで戻り命令を含む関数（naked属性）の変換（translate/naked.cpp）
    void convertNakedFunction(const mir::MirFunction& func);

    /// 基本ブロック変換
    void convertBasicBlock(const mir::BasicBlock& block);

    /// ステートメント変換
    void convertStatement(const mir::MirStatement& stmt);

    /// Assign文変換（statement/assign.cpp）
    void convertAssignStatement(const mir::MirStatement::AssignData& assign);

    /// placeがタグ付きユニオンのペイロード（field[1]）ならそのユニオン型（__TaggedUnion_名）を返し、それ以外はnullptr（statement/assign.cpp）
    hir::TypePtr taggedUnionOfPayloadPlace(const mir::MirPlace& place);

    /// インラインアセンブリ文変換（statement/asm.cpp）
    void convertAsmStatement(const mir::MirStatement::AsmData& asmData);

    /// ターミネータ変換
    void convertTerminator(const mir::MirTerminator& term);

    /// Callターミネータ変換（terminator/call.cpp）
    void convertCallTerminator(const mir::MirTerminator::CallData& callData);

    /// インターフェース/プリミティブimplのメソッド呼び出しディスパッチ（terminator/dispatch.cpp、処理した場合はtrue）
    bool generateMethodCallDispatch(const mir::MirTerminator::CallData& callData,
                                    std::vector<llvm::Value*>& args);

    /// 通常の直接/間接関数呼び出し生成（terminator/invoke.cpp）
    void generateRegularCall(const mir::MirTerminator::CallData& callData,
                             const std::string& funcName, bool isIndirectCall,
                             llvm::Value* funcPtrValue, std::vector<llvm::Value*>& args);

    /// 高階クロージャ呼び出しの環境化（C6、terminator/invoke.cpp）:
    /// __builtin_array_map/filter*_closureの可変個キャプチャ引数をスタック上のi64環境配列へ格納し、
    /// 環境からキャプチャを復元してラムダを呼ぶサンクを合成して args = [arr, size, サンク, env] へ正規化する
    void normalizeHofClosureArgs(const mir::MirTerminator::CallData& callData,
                                 const std::string& funcName, std::vector<llvm::Value*>& args);

    /// 右辺値変換
    llvm::Value* convertRvalue(const mir::MirRvalue& rvalue);

    /// オペランド変換
    llvm::Value* convertOperand(const mir::MirOperand& operand);

    /// Place変換（アドレス取得）
    llvm::Value* convertPlaceToAddress(const mir::MirPlace& place);

    /// デリファレンス直後の添字投影（MIRの p.*[i]）の意味
    enum class DerefIndexKind {
        None,  ///< デリファレンス直後の添字ではない、またはこの分類の対象外（指す先がスライス・インターフェース等）
        PointerArith,  ///< ポインタ演算 p[i] = *(p + i)。指す先の型の大きさで刻み、投影後の型は指す先の型のまま
        PointeeArray,  ///< 指す先の固定長配列の要素 (*p)[i]。要素型の大きさで刻み、投影後の型は要素型
        PointeePointer,  ///< 指す先のポインタを読んでからの添字 (*pp)[i]。投影後の型は指す先のポインタの要素型
    };

    /// place.projections[projIdx]（Index）の意味を分類する（operand.cpp。pointeeTypeは直前のDerefで得た指す先の型）
    DerefIndexKind classifyDerefIndex(const mir::MirPlace& place, size_t projIdx,
                                      const hir::TypePtr& pointeeType) const;

    /// 添字投影を適用した後の型（operand.cpp。読み出し・格納の型を求める射影の型追跡で共用する）
    hir::TypePtr indexProjectionResultType(const mir::MirPlace& place, size_t projIdx,
                                           const hir::TypePtr& currentType) const;

    /// 添字のローカルの値を読み、型の符号に合わせて64bitへ広げる（operand.cpp。読めなければnullptr）
    llvm::Value* loadIndexAsI64(mir::LocalId indexLocal);

    /// 添字・ポインタ演算の整数を64bitへ広げる（operators.cpp。typeが符号なしの整数型ならゼロ拡張、それ以外は符号拡張）
    llvm::Value* widenIndexToI64(llvm::Value* value, const hir::TypePtr& type);

    /// ポインタ演算の刻みを、候補の型のうち最初に見つかったポインタ型の指す先の大きさから求める（operators.cpp。どちらもポインタ型でなければ1）
    int64_t pointerArithElementSize(const hir::TypePtr& primary, const hir::TypePtr& fallback);

    /// 定数値変換
    llvm::Constant* convertConstant(const mir::MirConstant& value);

    /// 二項演算変換
    /// lhs_type/rhs_type: オペランドのHIR型（符号なしセマンティクス判定用。
    /// 比較演算のresult_typeはboolになるためオペランド型が必要）
    llvm::Value* convertBinaryOp(mir::MirBinaryOp op, llvm::Value* lhs, llvm::Value* rhs,
                                 const hir::TypePtr& result_type = nullptr,
                                 const hir::TypePtr& lhs_type = nullptr,
                                 const hir::TypePtr& rhs_type = nullptr);

    /// 単項演算変換
    llvm::Value* convertUnaryOp(mir::MirUnaryOp op, llvm::Value* operand);

    /// 集約値（構造体・ペイロード付きenum）の構造的等値比較を発行する（operators.cpp）。
    /// 間接参照（string/動的スライス）を含まない集約は従来どおり全バイト比較、含む場合はタグ+変種毎・フィールド毎の内容比較。
    /// LLVM構造体型へ解決できない場合はnullptr（呼び出し側がcatch-allへ委ねる）
    llvm::Value* emitAggregateEquals(llvm::Value* lhsPtr, llvm::Value* rhsPtr,
                                     const hir::TypePtr& type, int depth = 0);

    /// 指定アドレスの値を型主導で等値比較する（string=cm_strcmp、動的スライス=cm_slice_equal、集約=再帰、スカラー=icmp/fcmp。構成不能ならnullptr）
    llvm::Value* emitValueEqualsAt(llvm::Value* lhsPtr, llvm::Value* rhsPtr,
                                   const hir::TypePtr& type, int depth);

    /// タグ付きユニオンの等値比較（タグ一致確認+変種毎のペイロード比較）
    llvm::Value* emitTaggedUnionEquals(llvm::Value* lhsPtr, llvm::Value* rhsPtr,
                                       const hir::TypePtr& type, const mir::MirEnum& def,
                                       llvm::Type* aggTy, int depth);

    /// 領域のバイト等値比較（cm_array_equal、要素サイズ1）
    llvm::Value* emitBytesEquals(llvm::Value* lhsPtr, llvm::Value* rhsPtr, uint64_t size);

    /// 型が内容比較を要する間接参照（string/動的スライス）を含むか
    bool typeNeedsDeepEquals(const hir::TypePtr& type, int depth = 0);

    /// タグ付きユニオン型名からenum定義を引く（__TaggedUnion_接頭辞・型引数表記・特殊化サフィックスを剥がして照合）
    const mir::MirEnum* lookupEnumDefByTypeName(const std::string& rawName) const;

    /// 総称enumのメンバフィールド型を比較サイトの型引数で具象化する（置換不能な総称参照が残る場合はnullptr）
    hir::TypePtr concretizeEnumFieldType(const hir::TypePtr& fieldType, const mir::MirEnum& def,
                                         const hir::TypePtr& enumType) const;

    /// 論理AND演算（短絡評価付き）
    llvm::Value* convertLogicalAnd(llvm::Value* lhs, llvm::Value* rhs);

    /// 論理OR演算（短絡評価付き）
    llvm::Value* convertLogicalOr(llvm::Value* lhs, llvm::Value* rhs);

    /// フォーマット変換
    llvm::Value* convertFormatConvert(llvm::Value* value, const std::string& format_spec);

    /// 外部関数宣言
    llvm::Function* declareExternalFunction(const std::string& name);

    /// 組み込みランタイム関数宣言: print/型変換/文字列/スライス/配列系（runtime/builtins.cpp、該当しない場合はnullptr）
    llvm::Function* declareBuiltinRuntimeFunction(const std::string& name);

    /// システムランタイム関数宣言: net/atomic/channel/thread/http系（runtime/system.cpp、該当しない場合はnullptr）
    llvm::Function* declareSystemRuntimeFunction(const std::string& name);

    /// 組み込み関数呼び出し
    llvm::Value* callIntrinsic(const std::string& name, llvm::ArrayRef<llvm::Value*> args);

    /// パニック生成
    void generatePanic(const std::string& message);

    /// MIRオペランドからHIR型情報を取得
    hir::TypePtr getOperandType(const mir::MirOperand& operand);

    /// ポインタ型から指す先の型（pointee type）を取得
    llvm::Type* getPointeeType(const hir::TypePtr& ptrType);

    /// インターフェース型かどうかをチェック
    bool isInterfaceType(const std::string& typeName) const {
        return interfaceNames.count(typeName) > 0;
    }

    /// 構造体がABI上「小さい」かどうかをチェック（値渡し可能かどうか）
    /// System V ABI: 16バイト以下の構造体はレジスタで値渡し
    bool isSmallStruct(const hir::TypePtr& type);

    // 戻り値をsret（隠し出力ポインタ）で返すべき関数か（C14 Phase 4）。
    // 非extern・非main・戻り値が16バイト超の構造体・アドレス未取得（間接呼び出しされない）の場合true
    bool needsSretReturn(const mir::MirFunction& func);

    // アドレス取得された関数名（FunctionRefが呼び出し先以外のオペランドに現れる関数。
    // 関数ポインタ・vtable経由の間接呼び出しはsretのシグネチャ変換を追跡できないため除外する）
    std::unordered_set<std::string> addressTakenFunctions;

    // プログラム全体からアドレス取得された関数を収集する（convertの冒頭で呼ぶ）
    void collectAddressTakenFunctions(const std::vector<mir::MirFunctionPtr>& functions);
    // TypeAlias（typedef）を基底型に再帰的に解決するヘルパー
    hir::TypePtr resolveTypeAlias(const hir::TypePtr& type) const;

    /// インターフェース用のfat pointer型を取得（{i8* data, i8** vtable}）
    llvm::StructType* getInterfaceFatPtrType(const std::string& interfaceName);
    llvm::Value* createInterfaceFatPtr(llvm::Value* dataPtr, const std::string& concreteTypeName,
                                       const std::string& interfaceName);
    /// インターフェースupcast（MIRのiface_upcast Cast構築物）をfat pointer値へ変換
    llvm::Value* convertInterfaceUpcast(const mir::MirRvalue::CastData& castData);
    /// 値upcastのペイロードをヒープへ確保するターゲットか（malloc無しのベアメタルnoStdは元の格納場所を指す）
    bool interfaceBoxUsesHeap() const;
    /// インターフェース値が所有するboxを破棄する（vtable末尾の破棄スロットでペイロードを破棄し、ヒープのboxを解放する）
    void generateInterfaceBoxDrop(const std::string& interfaceName, llvm::Value* dataPtr,
                                  llvm::Value* vtablePtr);

    /// vtableを生成
    void generateVTables(const mir::MirProgram& program);

    /// インターフェースメソッド呼び出しを生成
    llvm::Value* generateInterfaceMethodCall(const std::string& interfaceName,
                                             const std::string& methodName, llvm::Value* receiver,
                                             llvm::ArrayRef<llvm::Value*> args);

    // ============================================================
    // Print/Format Helper Methods (implemented in print_codegen.cpp)
    // ============================================================

    /// print/println呼び出しを生成
    void generatePrintCall(const mir::MirTerminator::CallData& callData, bool isNewline);

    /// cm_format_string呼び出しを生成
    void generateFormatStringCall(const mir::MirTerminator::CallData& callData);

    /// cm_println_format/cm_print_format呼び出しを生成
    void generatePrintFormatCall(const mir::MirTerminator::CallData& callData, bool isNewline);

    /// 値を文字列に変換するコードを生成
    llvm::Value* generateValueToString(llvm::Value* value, const hir::TypePtr& hirType);

    /// フォーマット置換を生成（replace系関数の呼び出し）
    llvm::Value* generateFormatReplace(llvm::Value* currentStr, llvm::Value* value,
                                       const hir::TypePtr& hirType);
};

}  // namespace cm::codegen::llvm_backend