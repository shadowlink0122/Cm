#pragma once

#include "internal/base/debug/hir.hpp"
#include "internal/hir/nodes.hpp"
#include "internal/syntax/ast/decl.hpp"

#include <memory>
#include <set>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace cm::hir {

// ============================================================
// AST → HIR 変換
// ============================================================
class HirLowering {
   public:
    // メインエントリポイント
    HirProgram lower(ast::Program& program);

    // SVターゲットか否かを設定する（リダクション演算子を native 出力用にビルトイン呼び出しへ残すか、
    // 非SV向けに算術へ脱糖するかを切り替える。build.cpp が --target から設定する）
    void set_sv_target(bool enabled) { sv_target_ = enabled; }

   private:
    // SVターゲットフラグ（リダクション脱糖の分岐に使用）
    bool sv_target_ = false;
    // HIRを直接消費する文脈（#[test]関数・initialブロック。テストベンチ生成がHIR式を直接読むため、
    // SV専用ビルトインへの脱糖（part-select等）を抑止し従来のshift+mask式を維持する）
    bool hir_retained_context_ = false;
    // キャッシュ
    std::unordered_map<std::string, const ast::StructDecl*> struct_defs_;
    // インターフェイス名の集合（sizeof/alignofがfat pointerサイズを返すための判定用）
    std::unordered_set<std::string> interface_names_;
    std::unordered_map<std::string, const ast::FunctionDecl*> func_defs_;
    std::unordered_map<std::string, int64_t> enum_values_;
    std::unordered_map<std::string, const ast::EnumDecl*> enum_defs_;  // v0.13.0: Tagged Union
    std::unordered_map<std::string, int64_t> macro_values_;  // v0.13.0: int型定数マクロ
    std::unordered_map<std::string, std::string> macro_string_values_;  // v0.13.0: string型マクロ
    std::unordered_map<std::string, bool> macro_bool_values_;           // v0.13.0: bool型マクロ
    // 引数なしコンストラクタを持つ非総称型（表示形の完全一致で照合する）
    std::unordered_set<std::string> types_with_default_ctor_;
    // 引数なしコンストラクタを持つ総称構造体のimpl（基底名ごと。宣言型の具象化を対象型パターンと照合する）
    std::unordered_map<std::string, std::vector<const ast::ImplDecl*>> generic_default_ctor_impls_;
    std::unordered_map<std::string, TypePtr> typedef_defs_;        // typedef定義
    std::unordered_map<std::string, std::string> import_aliases_;  // インポートエイリアス

    // ラムダ関数のリスト（後でプログラムに追加）
    std::vector<std::unique_ptr<HirFunction>> lambda_functions_;

    // matchアームのパターン束縛（束縛名と束縛値の雛形）。ガードと式形式アーム本体を下ろす間だけ積み、識別子参照を雛形の複製へ置換する（後に積んだ内側の束縛が優先）
    std::vector<std::pair<std::string, const HirExprPtr*>> match_binding_scope_;

    // ヘルパー関数
    std::string get_default_member_name(const std::string& struct_name) const;
    void process_namespace(ast::ModuleDecl& mod, const std::string& parent_namespace,
                           HirProgram& hir);

    // 初期化子なし宣言の暗黙の既定コンストラクタ呼び出し（実装は ctor.cpp）
    void register_default_ctor(const ast::ImplDecl& impl);
    bool has_default_ctor(const ast::Type& type) const;
    bool match_impl_target(const ast::ImplDecl& impl, const ast::Type& pattern,
                           const ast::Type& actual,
                           std::unordered_map<std::string, std::string>& bindings) const;
    bool is_impl_type_param(const ast::ImplDecl& impl, const ast::Type& type) const;

    // 宣言のlowering
    HirDeclPtr lower_decl(ast::Decl& decl);
    HirDeclPtr lower_function(ast::FunctionDecl& func);
    HirDeclPtr lower_struct(ast::StructDecl& st);
    HirDeclPtr lower_interface(ast::InterfaceDecl& iface);
    HirDeclPtr lower_impl(ast::ImplDecl& impl);
    HirDeclPtr lower_import(ast::ImportDecl& imp);
    HirDeclPtr lower_use(ast::UseDecl& use);
    HirDeclPtr lower_enum(ast::EnumDecl& en);
    HirDeclPtr lower_typedef(ast::TypedefDecl& td);
    HirDeclPtr lower_global_var(ast::GlobalVarDecl& gv);
    HirDeclPtr lower_module(ast::ModuleDecl& mod);
    HirDeclPtr lower_extern_block(ast::ExternBlockDecl& extern_block);
    HirDeclPtr lower_initial_block(ast::InitialBlockDecl& initial_block);
    HirDeclPtr lower_macro(ast::MacroDecl& macro);  // v0.13.0

    // 文のlowering
    HirStmtPtr lower_stmt(ast::Stmt& stmt);
    HirStmtPtr lower_stmt_kind(ast::Stmt& stmt);
    HirStmtPtr lower_let(ast::LetStmt& let);
    HirStmtPtr lower_return(ast::ReturnStmt& ret);
    HirStmtPtr lower_if(ast::IfStmt& if_stmt);
    HirStmtPtr lower_while(ast::WhileStmt& while_stmt);
    HirStmtPtr lower_for(ast::ForStmt& for_stmt);
    HirStmtPtr lower_for_in(ast::ForInStmt& for_in);
    HirStmtPtr lower_switch(ast::SwitchStmt& switch_stmt);
    HirStmtPtr lower_expr_stmt(ast::ExprStmt& expr_stmt);
    HirStmtPtr lower_block(ast::BlockStmt& block);
    HirStmtPtr lower_defer(ast::DeferStmt& defer);
    HirStmtPtr lower_must_block(ast::MustBlockStmt& must);
    HirStmtPtr lower_match_as_stmt(ast::MatchExpr& match);  // v0.13.0: match文対応
    // SVターゲット: don't-careビットパターンを含む整数matchをswitchへ脱糖する（SV-N3。native casez出力用）。変換できない形はnullptrを返しif-elseチェーンへフォールバックする
    HirStmtPtr try_lower_match_as_masked_switch(ast::MatchExpr& match);
    std::unique_ptr<HirSwitchPattern> lower_pattern(ast::Pattern& pattern);

    // 式のlowering
    HirExprPtr lower_expr(ast::Expr& expr);
    HirExprPtr lower_literal(ast::LiteralExpr& lit, TypePtr type);
    HirExprPtr lower_binary(ast::BinaryExpr& binary, TypePtr type);
    HirExprPtr lower_unary(ast::UnaryExpr& unary, TypePtr type);
    HirExprPtr lower_call(ast::CallExpr& call, TypePtr type);
    // リダクション演算子（reduce_and/or/xor/nand/nor/xnor）の lowering（SV-N2）
    HirExprPtr lower_reduction(ast::CallExpr& call, const std::string& name);
    HirExprPtr lower_index(ast::IndexExpr& idx, TypePtr type);
    HirExprPtr lower_slice(ast::SliceExpr& slice, TypePtr type);
    HirExprPtr lower_member(ast::MemberExpr& mem, TypePtr type);
    // lower_memberの腕抽出ヘルパー: 組み込みResult/Optionメソッドの脱糖（非該当ならnullptr）
    HirExprPtr lower_member_sum_type(ast::MemberExpr& mem, const TypePtr& obj_type,
                                     const HirExprPtr& obj_hir);
    // lower_memberの腕抽出ヘルパー: 配列ビルトインメソッド（非該当ならnullptrを返しobj_hirは消費しない）
    HirExprPtr lower_member_array_builtin(ast::MemberExpr& mem, const TypePtr& obj_type,
                                          HirExprPtr& obj_hir);
    // lower_memberの腕抽出ヘルパー: 動的配列（スライス）ビルトインメソッド（非該当ならnullptr）
    HirExprPtr lower_member_slice_builtin(ast::MemberExpr& mem, const TypePtr& obj_type,
                                          HirExprPtr& obj_hir, const TypePtr& type);
    // lower_memberの腕抽出ヘルパー: 文字列ビルトインメソッド（非該当ならnullptr）
    HirExprPtr lower_member_string_builtin(ast::MemberExpr& mem, const TypePtr& obj_type,
                                           HirExprPtr& obj_hir);
    // lower_memberの腕抽出ヘルパー: メソッド解決用型名の正規化（固定長配列→スライスimpl変換の要否をout引数で返す）
    std::string resolve_method_type_name(const TypePtr& obj_type, const std::string& type_name,
                                         bool& needs_array_to_slice);
    // lower_memberの腕抽出ヘルパー: 関数型フィールドの呼び出し（非該当ならnullptr）
    HirExprPtr lower_member_field_fn_call(ast::MemberExpr& mem, const TypePtr& obj_type,
                                          HirExprPtr& obj_hir);
    HirExprPtr lower_ternary(ast::TernaryExpr& tern, TypePtr type);
    HirExprPtr lower_match(ast::MatchExpr& match, TypePtr type);
    HirExprPtr lower_struct_literal(ast::StructLiteralExpr& lit, TypePtr expected_type);
    HirExprPtr lower_array_literal(ast::ArrayLiteralExpr& lit, TypePtr expected_type);
    HirExprPtr lower_lambda(ast::LambdaExpr& lambda, TypePtr expected_type);

    // 演算子変換
    HirOperatorKind convert_operator_kind(ast::OperatorKind kind);
    HirBinaryOp convert_binary_op(ast::BinaryOp op);
    HirUnaryOp convert_unary_op(ast::UnaryOp op);
    HirBinaryOp get_base_op(ast::BinaryOp op);
    bool is_compound_assign(ast::BinaryOp op);
    bool is_comparison_op(ast::BinaryOp op);

    // 型サイズ計算（sizeof用）
    int64_t calculate_type_size(const TypePtr& type);
    int64_t calculate_type_align(const TypePtr& type);
    // sizeof/alignof用: 型名が指すenum宣言を引く（__TaggedUnion_接頭辞と型引数表記を剥がして照合し、enumでなければnullptr）
    const ast::EnumDecl* find_enum_decl(const TypePtr& type) const;
    // sizeof用: enum型のサイズ（ペイロード無しはint、ペイロード付きはタグ付きユニオンの実レイアウト）
    int64_t calculate_enum_size(const ast::EnumDecl& en, const TypePtr& type);

    // typedefエイリアスを実体型へ再帰解決する（matchペイロード束縛型の決定用）
    TypePtr resolve_typedef_alias(const TypePtr& type) const;
    std::pair<int64_t, int64_t> calculate_struct_layout(const std::vector<ast::Field>& fields);

    // デバッグ文字列
    std::string hir_binary_op_to_string(HirBinaryOp op);
    std::string hir_unary_op_to_string(HirUnaryOp op);

    // match式のヘルパー
    // matchアームのパターン束縛（束縛名・型と、束縛値の雛形）
    struct MatchBinding {
        std::string name;
        TypePtr type;
        HirExprPtr value;
    };
    HirExprPtr make_default_value(TypePtr type);
    HirExprPtr build_match_condition(const HirExprPtr& scrutinee, TypePtr scrutinee_type,
                                     const ast::MatchArm& arm);
    HirExprPtr build_single_pattern_condition(const HirExprPtr& scrutinee,
                                              const ast::MatchPattern& pattern);
    HirExprPtr clone_hir_expr(const HirExprPtr& expr);
    // ガード無しの _ や変数束縛のように、どの値にも無条件で一致するアームか
    static bool is_match_catch_all(const ast::MatchArm& arm);
    // ペイロード付きenumパターンのenum名（scrutineeの型名、無ければパターンの修飾名から求める）
    static std::string match_enum_name(const ast::MatchExpr& match);
    // EnumVariantWithBindingパターンのペイロード型（総称enumは型引数で具体化し、typedefエイリアスは実体型へ解決する）
    TypePtr match_payload_type(const ast::MatchExpr& match, const ast::MatchPattern& pattern,
                               const std::string& enum_name, const TypePtr& fallback) const;
    // アームのパターンが導入する束縛を集める
    std::vector<MatchBinding> collect_match_bindings(const ast::MatchExpr& match,
                                                     const ast::MatchArm& arm,
                                                     const HirExprPtr& scrutinee,
                                                     const TypePtr& scrutinee_type,
                                                     const std::string& enum_name);
    // パターン束縛を参照できる状態で式を下ろす（ガードと式形式アーム本体用）
    HirExprPtr lower_expr_with_match_bindings(ast::Expr& expr,
                                              const std::vector<MatchBinding>& bindings);
    // アームの一致条件（パターン検査とガードの論理積）。無条件に一致するアームはnullptrを返す
    HirExprPtr build_match_arm_condition(const HirExprPtr& scrutinee, const TypePtr& scrutinee_type,
                                         ast::MatchArm& arm,
                                         const std::vector<MatchBinding>& bindings);
};

}  // namespace cm::hir
