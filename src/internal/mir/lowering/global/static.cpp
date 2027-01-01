// グローバル変数の初期化子の静的評価（static.hpp）と、MIR loweringでの適用（MirLoweringBase::evaluate_global_inits）

#include "internal/mir/lowering/global/static.hpp"

#include "internal/mir/lowering/base.hpp"
#include "internal/mir/lowering/expr.hpp"
#include "internal/mir/passes/scalar/const_eval.hpp"
#include "internal/mir/passes/scalar/folding.hpp"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <limits>
#include <memory>
#include <optional>
#include <string>
#include <unordered_map>
#include <utility>
#include <variant>
#include <vector>

namespace cm::mir::global {
namespace {

using hir::TypeKind;

// 入れ子の深さの上限（病的に深い式・型で再帰が尽きないようにする。超えた式は実行時の初期化へ回す）
constexpr int kMaxDepth = 256;

// コード生成（LLVM）での整数の幅（charは8bit。isize・usizeは全ターゲットで64bit）。整数でない型は0
int codegen_int_width(TypeKind k) {
    switch (k) {
        case TypeKind::Tiny:
        case TypeKind::UTiny:
        case TypeKind::Char:
            return 8;
        case TypeKind::Short:
        case TypeKind::UShort:
            return 16;
        case TypeKind::Int:
        case TypeKind::UInt:
            return 32;
        case TypeKind::Long:
        case TypeKind::ULong:
        case TypeKind::ISize:
        case TypeKind::USize:
            return 64;
        default:
            return 0;
    }
}

// コード生成が符号なしの命令（udiv・urem・lshr・符号なし比較）と拡張（zext）を選ぶ型か（LLVMのコード生成の判定と同じ）
bool codegen_unsigned(TypeKind k) {
    switch (k) {
        case TypeKind::UTiny:
        case TypeKind::UShort:
        case TypeKind::UInt:
        case TypeKind::ULong:
        case TypeKind::USize:
        case TypeKind::UFloat:
        case TypeKind::UDouble:
        case TypeKind::Char:
            return true;
        default:
            return false;
    }
}

// 整数型か（isize・usizeを含む。charは含まない）
bool is_int(TypeKind k) {
    return k != TypeKind::Char && codegen_int_width(k) > 0;
}

// widthビットの値を符号拡張する
int64_t sign_extend(uint64_t v, int width) {
    if (width >= 64) {
        return static_cast<int64_t>(v);
    }
    const uint64_t mask = (1ULL << width) - 1;
    const uint64_t sign = 1ULL << (width - 1);
    return static_cast<int64_t>(((v & mask) ^ sign) - sign);
}

bool is_float(TypeKind k) {
    return k == TypeKind::Float || k == TypeKind::Double || k == TypeKind::UFloat ||
           k == TypeKind::UDouble;
}

// 32bit浮動小数か（値をfloatの精度へ丸めて保持する）
bool is_f32(TypeKind k) {
    return k == TypeKind::Float || k == TypeKind::UFloat;
}

// 符号なしの整数型か（浮動小数からの変換の飽和範囲を決める。コード生成のfptoui.satの対象と同じ）
bool is_unsigned_target(TypeKind k) {
    return k == TypeKind::UTiny || k == TypeKind::UShort || k == TypeKind::UInt ||
           k == TypeKind::ULong || k == TypeKind::USize || k == TypeKind::Char;
}

// 拡張がゼロ拡張になるソース型か（コード生成の整数の拡張・整数から浮動小数への変換と同じ判定）
bool zero_extends(const hir::TypePtr& t) {
    if (!t) {
        return false;
    }
    switch (t->kind) {
        case TypeKind::UTiny:
        case TypeKind::UShort:
        case TypeKind::UInt:
        case TypeKind::ULong:
        case TypeKind::USize:
        case TypeKind::Bool:
        case TypeKind::Char:
            return true;
        default:
            return false;
    }
}

double round_f32(double d) {
    return static_cast<double>(static_cast<float>(d));
}

// 整数の値を浮動小数へ変換する（コード生成のsitofp・uitofpと同じく、整数から直接目的の精度へ丸める）
double int_to_float(int64_t v, bool from_unsigned, bool to_f32) {
    if (from_unsigned) {
        const auto u = static_cast<uint64_t>(v);
        return to_f32 ? static_cast<double>(static_cast<float>(u)) : static_cast<double>(u);
    }
    return to_f32 ? static_cast<double>(static_cast<float>(v)) : static_cast<double>(v);
}

// 浮動小数を整数へ変換する（コード生成のfptosi.sat・fptoui.satと同じく0方向へ丸めて型の範囲へ飽和し、NaNは0）
int64_t saturate_to_int(double d, int width, bool is_unsigned) {
    if (std::isnan(d)) {
        return 0;
    }
    if (is_unsigned) {
        if (d <= 0.0) {
            return 0;
        }
        if (width >= 64) {
            // 2^64以上は最大値（18446744073709551615.0はdoubleで2^64に丸まる）
            if (d >= 18446744073709551615.0) {
                return static_cast<int64_t>(UINT64_MAX);
            }
            return static_cast<int64_t>(static_cast<uint64_t>(d));
        }
        const uint64_t max = (1ULL << width) - 1;
        if (d >= static_cast<double>(max)) {
            return static_cast<int64_t>(max);
        }
        return static_cast<int64_t>(static_cast<uint64_t>(d));
    }
    if (width >= 64) {
        // 9223372036854775807.0はdoubleで2^63に丸まる
        if (d >= 9223372036854775807.0) {
            return INT64_MAX;
        }
        if (d <= -9223372036854775808.0) {
            return INT64_MIN;
        }
        return static_cast<int64_t>(d);
    }
    const int64_t max = (1LL << (width - 1)) - 1;
    const int64_t min = -(1LL << (width - 1));
    if (d >= static_cast<double>(max)) {
        return max;
    }
    if (d <= static_cast<double>(min)) {
        return min;
    }
    return static_cast<int64_t>(d);
}

std::optional<MirBinaryOp> to_mir_binary_op(hir::HirBinaryOp op) {
    switch (op) {
        case hir::HirBinaryOp::Add:
            return MirBinaryOp::Add;
        case hir::HirBinaryOp::Sub:
            return MirBinaryOp::Sub;
        case hir::HirBinaryOp::Mul:
            return MirBinaryOp::Mul;
        case hir::HirBinaryOp::Div:
            return MirBinaryOp::Div;
        case hir::HirBinaryOp::Mod:
            return MirBinaryOp::Mod;
        case hir::HirBinaryOp::BitAnd:
            return MirBinaryOp::BitAnd;
        case hir::HirBinaryOp::BitOr:
            return MirBinaryOp::BitOr;
        case hir::HirBinaryOp::BitXor:
            return MirBinaryOp::BitXor;
        case hir::HirBinaryOp::Shl:
            return MirBinaryOp::Shl;
        case hir::HirBinaryOp::Shr:
            return MirBinaryOp::Shr;
        case hir::HirBinaryOp::Eq:
            return MirBinaryOp::Eq;
        case hir::HirBinaryOp::Ne:
            return MirBinaryOp::Ne;
        case hir::HirBinaryOp::Lt:
            return MirBinaryOp::Lt;
        case hir::HirBinaryOp::Gt:
            return MirBinaryOp::Gt;
        case hir::HirBinaryOp::Le:
            return MirBinaryOp::Le;
        case hir::HirBinaryOp::Ge:
            return MirBinaryOp::Ge;
        default:
            return std::nullopt;
    }
}

bool is_comparison(MirBinaryOp op) {
    return op == MirBinaryOp::Eq || op == MirBinaryOp::Ne || op == MirBinaryOp::Lt ||
           op == MirBinaryOp::Le || op == MirBinaryOp::Gt || op == MirBinaryOp::Ge;
}

// 比較の結果（a・bの大小関係から）
template <typename T>
bool static_compare(MirBinaryOp op, T a, T b) {
    switch (op) {
        case MirBinaryOp::Eq:
            return a == b;
        case MirBinaryOp::Ne:
            return a != b;
        case MirBinaryOp::Lt:
            return a < b;
        case MirBinaryOp::Le:
            return a <= b;
        case MirBinaryOp::Gt:
            return a > b;
        default:
            return a >= b;
    }
}

// 整数どうしの二項演算を、LLVMのコード生成と同じ規則で評価する。
// 被演算子はそれぞれの型の符号で幅の広い側（演算幅）へ拡張し、被演算子か結果型のどれかが符号なしなら符号なしの命令で演算する。
// シフト量は演算幅でmodを取り、結果は結果型の幅へ切り詰める。
// 結果型が演算幅より狭いとき（intとusizeの演算など）、下位ビットだけで決まらない演算は最適化の定数畳み込み（結果型の幅で演算する）と値が分かれるため評価しない
std::optional<MirConstant> int_binary(MirBinaryOp op, int64_t lv, TypeKind lk, int64_t rv,
                                      TypeKind rk, const hir::TypePtr& result_type) {
    const int w = std::max(codegen_int_width(lk), codegen_int_width(rk));
    const bool cmp = is_comparison(op);
    const int rw = cmp ? w : codegen_int_width(result_type->kind);
    // 結果型が演算幅より広いのは、被演算子の型が式の型と食い違う入れ子の式だけで、その値は最適化レベルで変わる
    if (w == 0 || rw == 0 || rw > w) {
        return std::nullopt;
    }
    if (rw < w && op != MirBinaryOp::Add && op != MirBinaryOp::Sub && op != MirBinaryOp::Mul &&
        op != MirBinaryOp::BitAnd && op != MirBinaryOp::BitOr && op != MirBinaryOp::BitXor) {
        return std::nullopt;
    }
    const bool uns = codegen_unsigned(lk) || codegen_unsigned(rk) ||
                     (!cmp && codegen_unsigned(result_type->kind));
    // 値は型の幅・符号で正規化済み（符号付きは符号拡張、符号なしはゼロ拡張）のため、下位wビットが演算幅へ拡張した値になる
    const uint64_t mask = w >= 64 ? ~0ULL : (1ULL << w) - 1;
    const uint64_t ul = static_cast<uint64_t>(lv) & mask;
    const uint64_t ur = static_cast<uint64_t>(rv) & mask;
    const int64_t sl = sign_extend(ul, w);
    const int64_t sr = sign_extend(ur, w);
    MirConstant out;
    if (cmp) {
        out.type = hir::make_bool();
        out.value = uns ? static_compare(op, ul, ur) : static_compare(op, sl, sr);
        return out;
    }
    const uint64_t amount = ur & static_cast<uint64_t>(w - 1);
    uint64_t res = 0;
    switch (op) {
        case MirBinaryOp::Add:
            res = ul + ur;
            break;
        case MirBinaryOp::Sub:
            res = ul - ur;
            break;
        case MirBinaryOp::Mul:
            res = ul * ur;
            break;
        case MirBinaryOp::Div:
            // ゼロ除算は実行時のパニックのため実行時の初期化へ回す
            if (ur == 0) {
                return std::nullopt;
            }
            // 符号付きの-1での除算は符号反転でラップする（INT_MIN / -1 は INT_MIN。10.10節）
            res = uns ? ul / ur : (sr == -1 ? 0 - ul : static_cast<uint64_t>(sl / sr));
            break;
        case MirBinaryOp::Mod:
            if (ur == 0) {
                return std::nullopt;
            }
            res = uns ? ul % ur : (sr == -1 ? 0 : static_cast<uint64_t>(sl % sr));
            break;
        case MirBinaryOp::BitAnd:
            res = ul & ur;
            break;
        case MirBinaryOp::BitOr:
            res = ul | ur;
            break;
        case MirBinaryOp::BitXor:
            res = ul ^ ur;
            break;
        case MirBinaryOp::Shl:
            res = ul << amount;
            break;
        case MirBinaryOp::Shr:
            // どれかが符号なしなら論理シフト、それ以外は算術シフト
            res = uns ? ul >> amount : static_cast<uint64_t>(sl >> amount);
            break;
        default:
            return std::nullopt;
    }
    // 演算幅の値を結果型へ格納する（狭ければ切り詰め）
    out.type = result_type;
    out.value = const_eval::normalize_int(sign_extend(res, w), result_type);
    return out;
}

// 浮動小数どうしの二項演算（コード生成と同じく、double・udoubleの被演算子を含めばdoubleで、float・ufloatどうしはfloatの精度で演算する）。
// floatどうしの四則演算はdoubleで演算してからfloatへ丸めても、floatで演算した値と同じになる
std::optional<MirConstant> float_binary(MirBinaryOp op, double a, TypeKind lk, double b,
                                        TypeKind rk, const hir::TypePtr& result_type) {
    MirConstant out;
    if (is_comparison(op)) {
        // ==と順序の比較はNaNを含むと偽、!=は真（コード生成のfcmp oeq・olt等とune）
        out.type = hir::make_bool();
        out.value = static_compare(op, a, b);
        return out;
    }
    double v = 0.0;
    switch (op) {
        case MirBinaryOp::Add:
            v = a + b;
            break;
        case MirBinaryOp::Sub:
            v = a - b;
            break;
        case MirBinaryOp::Mul:
            v = a * b;
            break;
        case MirBinaryOp::Div:
            if (b == 0.0) {
                // ゼロ除算はIEEE 754どおり符号付きの無限大（0 / 0はNaN）。C++のゼロ除算を避けて符号から求める
                if (a == 0.0 || std::isnan(a)) {
                    return std::nullopt;
                }
                v = std::signbit(a) != std::signbit(b) ? -std::numeric_limits<double>::infinity()
                                                       : std::numeric_limits<double>::infinity();
            } else {
                v = a / b;
            }
            break;
        case MirBinaryOp::Mod:
            // %はfmodと同じ（コード生成のfrem）。除数が0ならNaN
            if (b == 0.0) {
                return std::nullopt;
            }
            v = std::fmod(a, b);
            break;
        default:
            return std::nullopt;
    }
    if (is_f32(lk) && is_f32(rk)) {
        v = round_f32(v);
    }
    // NaNの符号とペイロードは実行するCPUの命令で変わるため、実行時の初期化へ回す
    if (std::isnan(v)) {
        return std::nullopt;
    }
    out.type = result_type;
    out.value = is_f32(result_type->kind) ? round_f32(v) : v;
    return out;
}

class Evaluator {
   public:
    explicit Evaluator(const StaticInitEnv& env) : env_(env) {}

    // 式を期待型（宣言型・要素型・フィールド型）の静的な値へ評価する
    std::optional<MirStaticInit> value(const hir::HirExpr& expr, const hir::TypePtr& expected,
                                       int depth);

   private:
    hir::TypePtr resolve(const hir::TypePtr& t) const {
        return (t && env_.resolve) ? env_.resolve(t) : t;
    }

    bool is_interface(const hir::TypePtr& t) const {
        return t && (t->kind == TypeKind::Interface ||
                     (t->kind == TypeKind::Struct && env_.interface_names &&
                      env_.interface_names->count(t->name) > 0));
    }

    const MirGlobalVar* find_global(const std::string& name) const {
        return env_.find_global ? env_.find_global(name) : nullptr;
    }

    // 構造体の定義と、フィールドの型（ジェネリック構造体は型引数で置換した型）
    struct StructLayout {
        const hir::HirStruct* def = nullptr;
        std::vector<hir::TypePtr> field_types;
    };
    std::optional<StructLayout> struct_layout(const hir::TypePtr& t) const;
    bool same_struct(const hir::TypePtr& a, const hir::TypePtr& b) const;
    bool representable(const hir::TypePtr& t, int depth) const;
    bool contains_generic_struct(const hir::TypePtr& t, int depth) const;
    MirStaticInit zero(const hir::TypePtr& t) const;
    bool matches_hir_type(const MirConstant& c, const hir::TypePtr& hir_type) const;

    std::optional<MirStaticInit> ternary_value(const hir::HirTernary& tern,
                                               const hir::TypePtr& tern_type,
                                               const hir::TypePtr& type, int depth);
    std::optional<MirStaticInit> array_value(const hir::HirExpr& expr, const hir::TypePtr& type,
                                             int depth);
    std::optional<MirStaticInit> struct_value(const hir::HirExpr& expr, const hir::TypePtr& type,
                                              int depth);
    std::optional<MirStaticInit> pointer_value(const hir::HirExpr& expr, const hir::TypePtr& type,
                                               int depth);

    std::optional<MirConstant> scalar(const hir::HirExpr& expr, int depth);
    std::optional<MirConstant> literal(const hir::HirLiteral& lit, const hir::TypePtr& type) const;
    std::optional<MirConstant> unary(const hir::HirUnary& un, int depth);
    std::optional<MirConstant> binary(const hir::HirBinary& bin, int depth);
    std::optional<MirConstant> convert(const MirConstant& c, const hir::TypePtr& to,
                                       bool explicit_cast) const;
    std::optional<MirConstant> normalize(const MirConstant& c, const hir::TypePtr& type) const;

    const StaticInitEnv& env_;
};

// 構造体の定義とフィールドの型（インターフェース・タグ付きユニオン・外部モジュール構造体は対象外）。
// ジェネリック構造体（typedef経由を含む）は、フィールドの型の型パラメータを型引数で置換する（コード生成の特殊化した構造体と同じフィールドの並び）
std::optional<Evaluator::StructLayout> Evaluator::struct_layout(const hir::TypePtr& t) const {
    if (!t || t->kind != TypeKind::Struct || is_interface(t) || !env_.struct_defs) {
        return std::nullopt;
    }
    auto it = env_.struct_defs->find(t->name);
    if (it == env_.struct_defs->end() || !it->second) {
        return std::nullopt;
    }
    const auto* def = it->second;
    // 型引数の数が型パラメータの数と合わない参照（型引数の省略など）は対象外
    if (def->is_extern || def->generic_params.size() != t->type_args.size()) {
        return std::nullopt;
    }
    std::unordered_map<std::string, hir::TypePtr> subst;
    for (size_t i = 0; i < def->generic_params.size(); ++i) {
        if (!t->type_args[i]) {
            return std::nullopt;
        }
        subst[def->generic_params[i].name] = t->type_args[i];
    }
    StructLayout layout;
    layout.def = def;
    layout.field_types.reserve(def->fields.size());
    for (const auto& field : def->fields) {
        layout.field_types.push_back(
            subst.empty() ? field.type : ast::substitute_type_params(field.type, subst));
    }
    return layout;
}

// 同じ構造体型か（名前と、ジェネリック構造体の型引数を比べる。typedef名は解決して比べる）
bool Evaluator::same_struct(const hir::TypePtr& a_in, const hir::TypePtr& b_in) const {
    const hir::TypePtr a = resolve(a_in);
    const hir::TypePtr b = resolve(b_in);
    if (!a || !b || a->kind != TypeKind::Struct || b->kind != TypeKind::Struct ||
        a->name != b->name || a->type_args.size() != b->type_args.size()) {
        return false;
    }
    for (size_t i = 0; i < a->type_args.size(); ++i) {
        const hir::TypePtr x = resolve(a->type_args[i]);
        const hir::TypePtr y = resolve(b->type_args[i]);
        if (!x || !y || ast::type_to_string(*x) != ast::type_to_string(*y)) {
            return false;
        }
    }
    return true;
}

// データ領域の初期値として静的に表せる型か。
// スライス・インターフェース値・ユニオン・タグ付きユニオンのenum・関数ポインタは、実行時の確保や表現の組み立てが要るため表さない
bool Evaluator::representable(const hir::TypePtr& t_in, int depth) const {
    if (depth > kMaxDepth) {
        return false;
    }
    const hir::TypePtr t = resolve(t_in);
    if (!t) {
        return false;
    }
    const TypeKind k = t->kind;
    if (is_int(k) || is_float(k) || k == TypeKind::Bool || k == TypeKind::Char ||
        k == TypeKind::String) {
        return true;
    }
    if (k == TypeKind::Pointer) {
        // インターフェースへのポインタはdataとvtableの組（fat pointer）で表すため対象外
        return !is_interface(resolve(t->element_type));
    }
    if (k == TypeKind::Array) {
        return t->array_size.has_value() && representable(t->element_type, depth + 1);
    }
    if (k == TypeKind::Struct) {
        const auto layout = struct_layout(t);
        if (!layout) {
            return false;
        }
        for (const auto& field_type : layout->field_types) {
            // フィールドの中のジェネリック構造体は、関数の本体がその型の値を作らないと特殊化した構造体のレイアウトが生成されないため対象外にする
            // 実行時の初期化子にすれば、初期化のコードがその型の値を作る
            if (contains_generic_struct(field_type, depth + 1) ||
                !representable(field_type, depth + 1)) {
                return false;
            }
        }
        return true;
    }
    return false;
}

// ジェネリック構造体の値を含む型か（固定長配列の要素と、構造体のフィールドをたどる。ポインタの先はレイアウトに関わらないのでたどらない）
bool Evaluator::contains_generic_struct(const hir::TypePtr& t_in, int depth) const {
    if (depth > kMaxDepth) {
        return true;
    }
    const hir::TypePtr t = resolve(t_in);
    if (!t) {
        return false;
    }
    if (t->kind == TypeKind::Array) {
        return contains_generic_struct(t->element_type, depth + 1);
    }
    if (t->kind != TypeKind::Struct) {
        return false;
    }
    if (!t->type_args.empty()) {
        return true;
    }
    const auto layout = struct_layout(t);
    if (!layout) {
        return false;
    }
    for (const auto& field_type : layout->field_types) {
        if (contains_generic_struct(field_type, depth + 1)) {
            return true;
        }
    }
    return false;
}

MirStaticInit Evaluator::zero(const hir::TypePtr& t) const {
    MirStaticInit z;
    z.kind = MirStaticInit::Kind::Zero;
    z.type = resolve(t);
    return z;
}

// 評価した値の型が、式のHIRの型とコード生成上同じ表現（整数は幅と符号、浮動小数は精度）か。
// 実行時のコードは演算の結果型をHIRの型から決め、被演算子の幅と符号をMIRの一時変数の型から決める。
// 2つが食い違う入れ子の式（intとusizeの演算の結果をさらに演算する式など）は、実行時の値が最適化レベルで変わるため評価しない
bool Evaluator::matches_hir_type(const MirConstant& c, const hir::TypePtr& hir_type) const {
    if (!hir_type || hir_type->is_error()) {
        return true;
    }
    const hir::TypePtr h = resolve(hir_type);
    const hir::TypePtr v = resolve(c.type);
    if (!h || !v) {
        return false;
    }
    if (codegen_int_width(h->kind) > 0 || codegen_int_width(v->kind) > 0) {
        return codegen_int_width(h->kind) == codegen_int_width(v->kind) &&
               codegen_unsigned(h->kind) == codegen_unsigned(v->kind);
    }
    if (is_float(h->kind) || is_float(v->kind)) {
        return is_float(h->kind) && is_float(v->kind) && is_f32(h->kind) == is_f32(v->kind);
    }
    return h->kind == v->kind;
}

std::optional<MirStaticInit> Evaluator::value(const hir::HirExpr& expr,
                                              const hir::TypePtr& expected, int depth) {
    if (depth > kMaxDepth) {
        return std::nullopt;
    }
    const hir::TypePtr type = resolve(expected);
    if (!type || !representable(type, 0)) {
        return std::nullopt;
    }

    // 静的な初期値を持つconstのグローバル変数の参照は、その値の複製になる（constは書き換えられないため実行時の読み出しと同じ値）
    if (const auto* var = std::get_if<std::unique_ptr<hir::HirVarRef>>(&expr.kind)) {
        if (*var && !(*var)->is_function_ref) {
            const MirGlobalVar* g = find_global((*var)->name);
            if (g && g->is_const && g->static_init) {
                const hir::TypePtr gt = resolve(g->type);
                if (gt && ast::type_to_string(*gt) == ast::type_to_string(*type)) {
                    MirStaticInit copy = *g->static_init;
                    copy.type = type;
                    return copy;
                }
                return std::nullopt;
            }
        }
    }

    const bool aggregate_or_pointer = type->kind == TypeKind::Array ||
                                      type->kind == TypeKind::Struct ||
                                      type->kind == TypeKind::Pointer;
    if (aggregate_or_pointer) {
        if (const auto* tern = std::get_if<std::unique_ptr<hir::HirTernary>>(&expr.kind)) {
            return *tern ? ternary_value(**tern, expr.type, type, depth + 1) : std::nullopt;
        }
    }

    switch (type->kind) {
        case TypeKind::Array:
            return array_value(expr, type, depth + 1);
        case TypeKind::Struct:
            return struct_value(expr, type, depth + 1);
        case TypeKind::Pointer:
            return pointer_value(expr, type, depth + 1);
        default:
            break;
    }

    // スカラは式の型で評価してから宣言型へ暗黙変換する（実行時の初期化のcoerce_to_expectedと同じ）
    auto c = scalar(expr, depth + 1);
    if (!c) {
        return std::nullopt;
    }
    auto converted = convert(*c, type, /*explicit_cast=*/false);
    if (!converted) {
        return std::nullopt;
    }
    MirStaticInit out;
    out.kind = MirStaticInit::Kind::Scalar;
    out.type = type;
    out.constant = std::move(*converted);
    return out;
}

// 条件が定数の三項演算子で、集約・ポインタを選ぶもの（選ばれた腕の値を三項演算子の型の一時へ複製してから格納するのと同じ値）
std::optional<MirStaticInit> Evaluator::ternary_value(const hir::HirTernary& tern,
                                                      const hir::TypePtr& tern_type,
                                                      const hir::TypePtr& type, int depth) {
    if (depth > kMaxDepth || !tern.condition || !tern.then_expr || !tern.else_expr) {
        return std::nullopt;
    }
    // 集約は三項演算子の型と選ばれた腕の型が宣言型と同じものだけを扱う（ポインタはどのポインタ型でもアドレスは同じ）
    auto same_shape = [&](const hir::TypePtr& t_in) {
        const hir::TypePtr t = resolve(t_in);
        if (!t) {
            return false;
        }
        if (type->kind == TypeKind::Pointer) {
            return true;
        }
        return ast::type_to_string(*t) == ast::type_to_string(*type);
    };
    if (!same_shape(tern_type)) {
        return std::nullopt;
    }
    auto cond = scalar(*tern.condition, depth + 1);
    if (!cond || !std::holds_alternative<bool>(cond->value)) {
        return std::nullopt;
    }
    const auto& arm = std::get<bool>(cond->value) ? tern.then_expr : tern.else_expr;
    if (!same_shape(arm->type)) {
        return std::nullopt;
    }
    return value(*arm, type, depth + 1);
}

// 固定長配列: 配列リテラルの各要素を要素型で評価し、省いた末尾の要素はゼロにする
std::optional<MirStaticInit> Evaluator::array_value(const hir::HirExpr& expr,
                                                    const hir::TypePtr& type, int depth) {
    const auto* arr = std::get_if<std::unique_ptr<hir::HirArrayLiteral>>(&expr.kind);
    if (!arr || !*arr || !type->array_size.has_value()) {
        return std::nullopt;
    }
    const auto& elems = (*arr)->elements;
    if (elems.size() > *type->array_size) {
        return std::nullopt;
    }
    const hir::TypePtr elem_type = resolve(type->element_type);
    MirStaticInit out;
    out.kind = MirStaticInit::Kind::Aggregate;
    out.type = type;
    out.elements.reserve(elems.size());
    for (const auto& elem : elems) {
        if (!elem) {
            return std::nullopt;
        }
        auto v = value(*elem, elem_type, depth + 1);
        if (!v) {
            return std::nullopt;
        }
        out.elements.push_back(std::move(*v));
    }
    // 要素数に満たない分はMirStaticInitの規約どおりゼロとして扱う（巨大な配列でゼロ要素を並べない）
    return out;
}

// 構造体: 構造体リテラルのフィールドを定義順へ写像して評価し、省いたフィールドはゼロにする
std::optional<MirStaticInit> Evaluator::struct_value(const hir::HirExpr& expr,
                                                     const hir::TypePtr& type, int depth) {
    const auto layout = struct_layout(type);
    const auto* lit = std::get_if<std::unique_ptr<hir::HirStructLiteral>>(&expr.kind);
    if (!layout || !lit || !*lit) {
        return std::nullopt;
    }
    // 型名付きのリテラルは宣言型と同じ構造体であることを確かめる（型名で決まらない`Pair<int>`のような表記は式の型で比べる）
    if (!(*lit)->type_name.empty() && !same_struct(hir::make_named((*lit)->type_name), type) &&
        !same_struct(expr.type, type)) {
        return std::nullopt;
    }
    const auto& fields = layout->def->fields;
    MirStaticInit out;
    out.kind = MirStaticInit::Kind::Aggregate;
    out.type = type;
    out.elements.resize(fields.size());
    std::vector<bool> assigned(fields.size(), false);
    for (const auto& field : (*lit)->fields) {
        if (!field.value) {
            return std::nullopt;
        }
        size_t idx = fields.size();
        for (size_t i = 0; i < fields.size(); ++i) {
            if (fields[i].name == field.name) {
                idx = i;
                break;
            }
        }
        if (idx >= fields.size() || assigned[idx]) {
            return std::nullopt;
        }
        auto v = value(*field.value, layout->field_types[idx], depth + 1);
        if (!v) {
            return std::nullopt;
        }
        out.elements[idx] = std::move(*v);
        assigned[idx] = true;
    }
    for (size_t i = 0; i < fields.size(); ++i) {
        if (!assigned[i]) {
            out.elements[i] = zero(layout->field_types[i]);
        }
    }
    return out;
}

// ポインタ: null、グローバル変数のアドレス、整数・文字列リテラル・ポインタからのキャスト
std::optional<MirStaticInit> Evaluator::pointer_value(const hir::HirExpr& expr,
                                                      const hir::TypePtr& type, int depth) {
    if (depth > kMaxDepth) {
        return std::nullopt;
    }
    MirStaticInit out;
    out.type = type;

    if (const auto* lit = std::get_if<std::unique_ptr<hir::HirLiteral>>(&expr.kind)) {
        if (*lit && std::holds_alternative<std::monostate>((*lit)->value)) {
            out.kind = MirStaticInit::Kind::Scalar;
            out.constant.value = std::monostate{};
            out.constant.type = type;
            return out;
        }
        return std::nullopt;
    }

    // &グローバル変数（変数全体の先頭アドレス。要素・フィールドのアドレスは実行時の初期化へ回す）
    if (const auto* un = std::get_if<std::unique_ptr<hir::HirUnary>>(&expr.kind)) {
        if (!*un || (*un)->op != hir::HirUnaryOp::AddrOf || !(*un)->operand) {
            return std::nullopt;
        }
        const auto* var = std::get_if<std::unique_ptr<hir::HirVarRef>>(&(*un)->operand->kind);
        if (!var || !*var || (*var)->is_function_ref) {
            return std::nullopt;
        }
        const MirGlobalVar* g = find_global((*var)->name);
        if (!g) {
            return std::nullopt;
        }
        out.kind = MirStaticInit::Kind::Address;
        out.global_name = g->name;
        return out;
    }

    if (const auto* cast = std::get_if<std::unique_ptr<hir::HirCast>>(&expr.kind)) {
        if (!*cast || (*cast)->check_only || !(*cast)->operand) {
            return std::nullopt;
        }
        const hir::TypePtr target = resolve((*cast)->target_type);
        const hir::TypePtr src = resolve((*cast)->operand->type);
        if (!target || target->kind != TypeKind::Pointer || !src) {
            return std::nullopt;
        }
        // ポインタどうしのキャストは同じアドレス（不透明ポインタのため表現は変わらない）
        if (src->kind == TypeKind::Pointer) {
            if (!representable(src, 0)) {
                return std::nullopt;
            }
            auto inner = pointer_value(*(*cast)->operand, src, depth + 1);
            if (!inner) {
                return std::nullopt;
            }
            inner->type = type;
            inner->constant.type = type;
            return inner;
        }
        // 整数からのキャスト（inttoptrは整数型の幅からゼロ拡張するため、負の値も符号拡張しない）
        if (is_int(src->kind)) {
            auto c = scalar(*(*cast)->operand, depth + 1);
            if (!c || !std::holds_alternative<int64_t>(c->value)) {
                return std::nullopt;
            }
            const uint64_t addr =
                const_eval::normalize_uint(std::get<int64_t>(c->value), resolve(c->type));
            out.kind = MirStaticInit::Kind::Scalar;
            out.constant.value = static_cast<int64_t>(addr);
            out.constant.type = type;
            return out;
        }
        // 文字列リテラルからのキャスト（文字列のバイト列の先頭アドレス）
        if (src->kind == TypeKind::String) {
            auto c = scalar(*(*cast)->operand, depth + 1);
            if (!c || !std::holds_alternative<std::string>(c->value)) {
                return std::nullopt;
            }
            out.kind = MirStaticInit::Kind::Scalar;
            out.constant.value = std::get<std::string>(c->value);
            out.constant.type = type;
            return out;
        }
        return std::nullopt;
    }
    return std::nullopt;
}

// 式自身の型のスカラ値（整数・浮動小数・bool・char・文字列）を評価する
std::optional<MirConstant> Evaluator::scalar(const hir::HirExpr& expr, int depth) {
    if (depth > kMaxDepth) {
        return std::nullopt;
    }
    const hir::TypePtr type = resolve(expr.type);

    if (const auto* lit = std::get_if<std::unique_ptr<hir::HirLiteral>>(&expr.kind)) {
        return *lit ? literal(**lit, type) : std::nullopt;
    }

    // スカラのconst（定数畳み込み済みのもの、または先に静的な初期値を評価したもの）
    if (const auto* var = std::get_if<std::unique_ptr<hir::HirVarRef>>(&expr.kind)) {
        if (!*var || (*var)->is_function_ref) {
            return std::nullopt;
        }
        if (env_.const_values) {
            auto it = env_.const_values->find((*var)->name);
            if (it != env_.const_values->end()) {
                return normalize(it->second, resolve(it->second.type));
            }
        }
        // 定数畳み込みの対象外の式（asを含む式など）で初期化したconstは、静的な初期値を読む（constは書き換えられないため実行時の読み出しと同じ値）
        const MirGlobalVar* g = find_global((*var)->name);
        if (g && g->is_const && g->static_init &&
            g->static_init->kind == MirStaticInit::Kind::Scalar) {
            const hir::TypePtr gt = resolve(g->type);
            if (gt && gt->kind != TypeKind::Pointer) {
                return normalize(g->static_init->constant, gt);
            }
        }
        return std::nullopt;
    }

    if (const auto* un = std::get_if<std::unique_ptr<hir::HirUnary>>(&expr.kind)) {
        return *un ? unary(**un, depth + 1) : std::nullopt;
    }

    if (const auto* bin = std::get_if<std::unique_ptr<hir::HirBinary>>(&expr.kind)) {
        return *bin ? binary(**bin, depth + 1) : std::nullopt;
    }

    // 条件が定数の三項演算子は選ばれた腕の値（腕の値は三項演算子の型の一時へ格納される）
    if (const auto* tern = std::get_if<std::unique_ptr<hir::HirTernary>>(&expr.kind)) {
        if (!*tern || !(*tern)->condition || !(*tern)->then_expr || !(*tern)->else_expr || !type) {
            return std::nullopt;
        }
        auto cond = scalar(*(*tern)->condition, depth + 1);
        if (!cond || !std::holds_alternative<bool>(cond->value)) {
            return std::nullopt;
        }
        const auto& arm = std::get<bool>(cond->value) ? (*tern)->then_expr : (*tern)->else_expr;
        auto v = scalar(*arm, depth + 1);
        if (!v) {
            return std::nullopt;
        }
        // 格納の暗黙変換が値を保つ組（整数どうし・浮動小数どうし・同じ種類）だけを扱う
        const hir::TypePtr at = resolve(v->type);
        if (!at || !((is_int(at->kind) && is_int(type->kind)) ||
                     (is_float(at->kind) && is_float(type->kind)) || at->kind == type->kind)) {
            return std::nullopt;
        }
        return convert(*v, type, /*explicit_cast=*/false);
    }

    // asによる明示的な変換（ポインタへの変換はpointer_valueが扱う）
    if (const auto* cast = std::get_if<std::unique_ptr<hir::HirCast>>(&expr.kind)) {
        if (!*cast || (*cast)->check_only || !(*cast)->operand) {
            return std::nullopt;
        }
        const hir::TypePtr target = resolve((*cast)->target_type);
        if (!target || target->kind == TypeKind::Pointer) {
            return std::nullopt;
        }
        auto v = scalar(*(*cast)->operand, depth + 1);
        if (!v) {
            return std::nullopt;
        }
        return convert(*v, target, /*explicit_cast=*/true);
    }

    return std::nullopt;
}

// リテラルを式の型の値にする（整数は型の幅・符号へ正規化し、float型はfloatの精度へ丸める）
std::optional<MirConstant> Evaluator::literal(const hir::HirLiteral& lit,
                                              const hir::TypePtr& type) const {
    // SVの幅付きリテラルと、整形を伴う補間文字列は対象外
    if (!type || lit.bit_info || !lit.interp_parts.empty()) {
        return std::nullopt;
    }
    MirConstant c;
    c.type = type;
    const TypeKind k = type->kind;
    if (const auto* iv = std::get_if<int64_t>(&lit.value)) {
        if (is_int(k)) {
            c.value = const_eval::normalize_int(*iv, type);
            return c;
        }
        if (is_float(k)) {
            c.value = int_to_float(*iv, /*from_unsigned=*/false, is_f32(k));
            return c;
        }
        return std::nullopt;
    }
    if (const auto* dv = std::get_if<double>(&lit.value)) {
        if (is_float(k)) {
            c.value = is_f32(k) ? round_f32(*dv) : *dv;
            return c;
        }
        return std::nullopt;
    }
    if (const auto* bv = std::get_if<bool>(&lit.value)) {
        if (k == TypeKind::Bool) {
            c.value = *bv;
            return c;
        }
        return std::nullopt;
    }
    if (const auto* cv = std::get_if<char>(&lit.value)) {
        if (k == TypeKind::Char) {
            c.value = *cv;
            return c;
        }
        if (is_int(k)) {
            c.value = const_eval::normalize_int(
                static_cast<int64_t>(static_cast<unsigned char>(*cv)), type);
            return c;
        }
        return std::nullopt;
    }
    if (const auto* sv = std::get_if<std::string>(&lit.value)) {
        if (k == TypeKind::String) {
            c.value = *sv;
            return c;
        }
        return std::nullopt;
    }
    // null（ポインタの文脈はpointer_valueが扱う）
    return std::nullopt;
}

// 単項演算（-・~・!。結果は被演算子の型で、2の補数でラップする）
std::optional<MirConstant> Evaluator::unary(const hir::HirUnary& un, int depth) {
    if (!un.operand || depth > kMaxDepth) {
        return std::nullopt;
    }
    MirUnaryOp op;
    switch (un.op) {
        case hir::HirUnaryOp::Neg:
            op = MirUnaryOp::Neg;
            break;
        case hir::HirUnaryOp::Not:
            op = MirUnaryOp::Not;
            break;
        case hir::HirUnaryOp::BitNot:
            op = MirUnaryOp::BitNot;
            break;
        default:
            return std::nullopt;
    }
    auto operand = scalar(*un.operand, depth + 1);
    // 実行時のコードは結果の一時変数の型を被演算子のHIRの型から決めるため、評価した値の型と同じ表現のときだけ扱う
    if (!operand || !matches_hir_type(*operand, un.operand->type)) {
        return std::nullopt;
    }
    // charの値の符号反転・ビット反転は型検査が受理しない
    if (std::holds_alternative<char>(operand->value)) {
        return std::nullopt;
    }
    auto result = opt::ConstantFolding::eval_unary_op(op, *operand);
    if (!result) {
        return std::nullopt;
    }
    return normalize(*result, resolve(result->type));
}

// 二項演算（コード生成と同じ規則で評価する。算術の結果型は式のloweringと共有する規則で決める）
std::optional<MirConstant> Evaluator::binary(const hir::HirBinary& bin, int depth) {
    if (!bin.lhs || !bin.rhs || bin.op == hir::HirBinaryOp::Assign || depth > kMaxDepth) {
        return std::nullopt;
    }
    auto l = scalar(*bin.lhs, depth + 1);
    auto r = scalar(*bin.rhs, depth + 1);
    if (!l || !r) {
        return std::nullopt;
    }

    // 論理演算（定数どうしでは短絡評価の有無が結果に影響しない）
    if (bin.op == hir::HirBinaryOp::And || bin.op == hir::HirBinaryOp::Or) {
        const auto* lb = std::get_if<bool>(&l->value);
        const auto* rb = std::get_if<bool>(&r->value);
        if (!lb || !rb) {
            return std::nullopt;
        }
        MirConstant c;
        c.type = hir::make_bool();
        c.value = bin.op == hir::HirBinaryOp::And ? (*lb && *rb) : (*lb || *rb);
        return c;
    }

    const auto op = to_mir_binary_op(bin.op);
    const hir::TypePtr lt = resolve(l->type);
    const hir::TypePtr rt = resolve(r->type);
    // 被演算子の値の型が式のHIRの型と食い違う入れ子の式は、実行時の値が最適化レベルで変わるため評価しない
    if (!op || !lt || !rt || !matches_hir_type(*l, bin.lhs->type) ||
        !matches_hir_type(*r, bin.rhs->type)) {
        return std::nullopt;
    }
    const bool cmp = is_comparison(*op);

    // 算術の結果型（実行時のコードと同じく被演算子のHIRの型から決め、HIRの型が無ければ値の型を使う）
    hir::TypePtr result_type = hir::make_bool();
    if (!cmp) {
        auto operand_type = [](const hir::HirExpr& e, const hir::TypePtr& value_type) {
            return (e.type && !e.type->is_error()) ? e.type : value_type;
        };
        result_type = resolve(cm_arithmetic_result_type(operand_type(*bin.lhs, l->type),
                                                        operand_type(*bin.rhs, r->type)));
        if (!result_type) {
            return std::nullopt;
        }
    }

    // 整数どうし（isize・usizeを含む。charは比較だけ。charは符号なし8bitとして比べる）
    auto int_value = [](const MirConstant& c, TypeKind k) -> std::optional<int64_t> {
        if (const auto* iv = std::get_if<int64_t>(&c.value)) {
            if (is_int(k)) {
                return *iv;
            }
        }
        if (const auto* cv = std::get_if<char>(&c.value)) {
            if (k == TypeKind::Char) {
                return static_cast<int64_t>(static_cast<unsigned char>(*cv));
            }
        }
        return std::nullopt;
    };
    const auto li = int_value(*l, lt->kind);
    const auto ri = int_value(*r, rt->kind);
    if (li && ri) {
        if (!cmp && (lt->kind == TypeKind::Char || rt->kind == TypeKind::Char ||
                     !is_int(result_type->kind))) {
            return std::nullopt;
        }
        return int_binary(*op, *li, lt->kind, *ri, rt->kind, result_type);
    }

    // 浮動小数どうし（ufloat・udoubleを含む。整数との混在は型検査がキャストを挿入済み）
    const auto* lf = std::get_if<double>(&l->value);
    const auto* rf = std::get_if<double>(&r->value);
    if (lf && rf && is_float(lt->kind) && is_float(rt->kind)) {
        if (!cmp && !is_float(result_type->kind)) {
            return std::nullopt;
        }
        return float_binary(*op, *lf, lt->kind, *rf, rt->kind, result_type);
    }

    // boolどうしの比較（falseを0、trueを1として比べる）
    const auto* lb = std::get_if<bool>(&l->value);
    const auto* rb = std::get_if<bool>(&r->value);
    if (lb && rb && cmp) {
        MirConstant c;
        c.type = hir::make_bool();
        c.value = static_compare(*op, *lb ? 1 : 0, *rb ? 1 : 0);
        return c;
    }

    // 文字列の連結・比較とポインタの演算は実行時の初期化へ回す（ポインタの値はリンク時・ロード時に決まる）
    return std::nullopt;
}

// 値を型の表現へ正規化する（整数は型の幅・符号へ、float型はfloatの精度へ）
std::optional<MirConstant> Evaluator::normalize(const MirConstant& c,
                                                const hir::TypePtr& type) const {
    if (!type) {
        return std::nullopt;
    }
    MirConstant out = c;
    out.type = type;
    const TypeKind k = type->kind;
    if (const auto* iv = std::get_if<int64_t>(&c.value)) {
        if (is_int(k)) {
            out.value = const_eval::normalize_int(*iv, type);
            return out;
        }
        if (is_float(k)) {
            out.value = int_to_float(*iv, /*from_unsigned=*/false, is_f32(k));
            return out;
        }
        return std::nullopt;
    }
    if (const auto* dv = std::get_if<double>(&c.value)) {
        if (!is_float(k)) {
            return std::nullopt;
        }
        out.value = is_f32(k) ? round_f32(*dv) : *dv;
        return out;
    }
    if (std::holds_alternative<bool>(c.value)) {
        return k == TypeKind::Bool ? std::optional<MirConstant>(out) : std::nullopt;
    }
    if (std::holds_alternative<char>(c.value)) {
        return k == TypeKind::Char ? std::optional<MirConstant>(out) : std::nullopt;
    }
    if (std::holds_alternative<std::string>(c.value)) {
        return k == TypeKind::String ? std::optional<MirConstant>(out) : std::nullopt;
    }
    return std::nullopt;
}

// 値を別の型へ変換する（コード生成のasと格納の変換と同じ意味論）。
// explicit_castがfalseの暗黙変換では、型検査が暗黙には許さない変換（浮動小数→整数・数値→bool）を扱わない
std::optional<MirConstant> Evaluator::convert(const MirConstant& c, const hir::TypePtr& to,
                                              bool explicit_cast) const {
    if (!to) {
        return std::nullopt;
    }
    const hir::TypePtr from = resolve(c.type);
    const TypeKind k = to->kind;
    MirConstant out;
    out.type = to;

    if (k == TypeKind::Bool) {
        if (const auto* bv = std::get_if<bool>(&c.value)) {
            out.value = *bv;
            return out;
        }
        if (!explicit_cast) {
            return std::nullopt;
        }
        // as boolは0との比較（浮動小数は非順序比較でNaNは真、-0.0は偽）
        if (const auto* iv = std::get_if<int64_t>(&c.value)) {
            out.value = (*iv != 0);
            return out;
        }
        if (const auto* cv = std::get_if<char>(&c.value)) {
            out.value = (*cv != 0);
            return out;
        }
        if (const auto* dv = std::get_if<double>(&c.value)) {
            out.value = (*dv != 0.0);
            return out;
        }
        return std::nullopt;
    }

    if (is_int(k) || k == TypeKind::Char) {
        int64_t v = 0;
        if (const auto* iv = std::get_if<int64_t>(&c.value)) {
            // 値はソース型の幅・符号で正規化済み（符号付きは符号拡張、符号なしはゼロ拡張）のため、目的の型への正規化が切り詰めと拡張になる
            v = *iv;
        } else if (const auto* bv = std::get_if<bool>(&c.value)) {
            v = *bv ? 1 : 0;
        } else if (const auto* cv = std::get_if<char>(&c.value)) {
            v = static_cast<int64_t>(static_cast<unsigned char>(*cv));
        } else if (const auto* dv = std::get_if<double>(&c.value)) {
            if (!explicit_cast) {
                return std::nullopt;
            }
            const int width = k == TypeKind::Char ? 8 : const_eval::integer_bit_width(to);
            if (width <= 0) {
                return std::nullopt;
            }
            v = saturate_to_int(*dv, width, is_unsigned_target(k));
        } else {
            return std::nullopt;
        }
        if (k == TypeKind::Char) {
            out.value = static_cast<char>(static_cast<unsigned char>(v & 0xFF));
        } else {
            out.value = const_eval::normalize_int(v, to);
        }
        return out;
    }

    if (is_float(k)) {
        if (const auto* dv = std::get_if<double>(&c.value)) {
            out.value = is_f32(k) ? round_f32(*dv) : *dv;
            return out;
        }
        if (const auto* iv = std::get_if<int64_t>(&c.value)) {
            out.value = int_to_float(*iv, zero_extends(from), is_f32(k));
            return out;
        }
        if (const auto* cv = std::get_if<char>(&c.value)) {
            out.value = int_to_float(static_cast<int64_t>(static_cast<unsigned char>(*cv)),
                                     /*from_unsigned=*/true, is_f32(k));
            return out;
        }
        if (const auto* bv = std::get_if<bool>(&c.value)) {
            out.value = *bv ? 1.0 : 0.0;
            return out;
        }
        return std::nullopt;
    }

    if (k == TypeKind::String) {
        if (const auto* sv = std::get_if<std::string>(&c.value)) {
            out.value = *sv;
            return out;
        }
        return std::nullopt;
    }
    return std::nullopt;
}

}  // namespace

std::optional<MirStaticInit> evaluate_static_init(const hir::HirExpr& expr,
                                                  const hir::TypePtr& declared_type,
                                                  const StaticInitEnv& env) {
    Evaluator evaluator(env);
    return evaluator.value(expr, declared_type, 0);
}

}  // namespace cm::mir::global

namespace cm::mir {

// グローバル変数の初期化子を静的な初期値へ評価し、実行時の初期化関数の要否を決める
void MirLoweringBase::evaluate_global_inits() {
    // 静的な初期値を出力しない出力先（JS）も、初期化関数の中で定数だけの初期化子を先に評価する順序を決めるために評価する（SVは初期化関数を持たないため評価しない）
    if (global_init_policy_.static_data || global_init_policy_.runtime_function) {
        std::unordered_map<std::string, const MirGlobalVar*> by_name;
        for (const auto& gv : mir_program.global_vars) {
            if (gv) {
                by_name[gv->name] = gv.get();
            }
        }
        global::StaticInitEnv env;
        env.resolve = [this](const hir::TypePtr& t) { return resolve_typedef(t); };
        env.struct_defs = &struct_defs;
        env.interface_names = &interface_names;
        env.const_values = &global_const_values;
        env.find_global = [&by_name](const std::string& name) -> const MirGlobalVar* {
            auto it = by_name.find(name);
            return it != by_name.end() ? it->second : nullptr;
        };
        // 宣言順に評価する（先に評価したconstの集約を後の初期化子が参照できる）
        for (auto& gv : mir_program.global_vars) {
            if (!gv || !gv->init_expr || gv->is_assign) {
                continue;
            }
            if (auto value = global::evaluate_static_init(*gv->init_expr, gv->type, env)) {
                gv->static_init = std::make_unique<MirStaticInit>(std::move(*value));
            }
        }
    }

    global_init_function_needed_ = false;
    if (global_init_policy_.runtime_function) {
        for (const auto& gv : mir_program.global_vars) {
            // 静的な初期値を出力しない出力先（JS）は、定数だけの初期化子も初期化関数で評価する
            if (gv && gv->init_expr && (!global_init_policy_.static_data || !gv->static_init)) {
                global_init_function_needed_ = true;
                break;
            }
        }
    }
}

}  // namespace cm::mir
