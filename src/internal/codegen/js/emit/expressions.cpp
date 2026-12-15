#include "internal/codegen/js/codegen.hpp"
#include "internal/codegen/js/types.hpp"
#include "internal/syntax/ast/typedef.hpp"

#include <algorithm>
#include <iomanip>
#include <sstream>
#include <string>
#include <type_traits>
#include <variant>
#include <vector>

namespace cm::codegen::js {

using ast::TypeKind;

namespace {

// ユニオン型の変種一覧から、指定した型に対応するタグ（変種インデックス）を返す。
// 判定できない場合は-1（LLVMバックエンドのcomputeExpectedUnionTagと同じ判定基準）
int computeUnionTag(const hir::TypePtr& union_type, const hir::TypePtr& value_type) {
    if (!union_type || !value_type) {
        return -1;
    }
    auto variants = ast::union_variant_types(union_type);
    // nullリテラルはcheckerでvoid型が付くため、Null変種との照合ではNull扱いにする
    const auto value_kind_for_match =
        value_type->kind == TypeKind::Void ? TypeKind::Null : value_type->kind;
    for (size_t vi = 0; vi < variants.size(); ++vi) {
        const auto& v = variants[vi];
        if (!v) {
            continue;
        }
        if (v->kind == value_kind_for_match &&
            (v->kind != TypeKind::Struct || v->name == value_type->name)) {
            return static_cast<int>(vi);
        }
    }
    return -1;
}

// boxedタグ付きユニオン（{field0: tag, field1: value}）かどうかのJS実行時判定式
std::string unionBoxedCheck(const std::string& v) {
    return "(" + v + " !== null && typeof " + v + " === \"object\" && " + v +
           ".field0 !== undefined)";
}

}  // namespace

std::string JSCodeGen::emitRvalue(const mir::MirRvalue& rvalue, const mir::MirFunction& func) {
    switch (rvalue.kind) {
        case mir::MirRvalue::Use: {
            const auto& data = std::get<mir::MirRvalue::UseData>(rvalue.data);
            // 代入時の構造体Copyはクローンを適用
            return emitOperandWithClone(*data.operand, func);
        }

        case mir::MirRvalue::BinaryOp: {
            const auto& data = std::get<mir::MirRvalue::BinaryOpData>(rvalue.data);
            std::string lhs = emitOperand(*data.lhs, func);
            std::string rhs = emitOperand(*data.rhs, func);
            std::string op = emitBinaryOp(data.op);

            auto lhsType = getOperandType(*data.lhs, func);
            auto rhsType = getOperandType(*data.rhs, func);

            // ポインタ演算: result_typeがPointerの場合（加算・減算）
            if (data.result_type && data.result_type->kind == TypeKind::Pointer) {
                // ポインタ加算: ptr + n → __cm_ptr_add(ptr, n)。
                // 整数を左に書いた n + ptr も同じ位置にする（左辺をポインタとして扱うと、整数の値へ添字を足した壊れた値になっていた）
                if (data.op == mir::MirBinaryOp::Add) {
                    if (lhsType && lhsType->is_integer()) {
                        return "__cm_ptr_add(" + rhs + ", " + lhs + ")";
                    }
                    return "__cm_ptr_add(" + lhs + ", " + rhs + ")";
                }
                // ポインタ減算: ptr - n → __cm_ptr_sub(ptr, n)
                if (data.op == mir::MirBinaryOp::Sub) {
                    return "__cm_ptr_sub(" + lhs + ", " + rhs + ")";
                }
            }

            // ポインタどうしの差: 要素数の差をlong（JSではBigInt）で返す。
            // 64bit整数の経路へ渡すと、ポインタオブジェクトをBigIntへ変換しようとして実行時エラーになる
            if (data.op == mir::MirBinaryOp::Sub && lhsType && lhsType->kind == TypeKind::Pointer &&
                rhsType && rhsType->kind == TypeKind::Pointer) {
                return "BigInt(" + lhs + ".__idx - " + rhs + ".__idx)";
            }

            // ポインタ比較: 両オペランドがPointerの場合
            if (lhsType && lhsType->kind == TypeKind::Pointer && rhsType &&
                rhsType->kind == TypeKind::Pointer) {
                // Eq/Neはnull安全なヘルパーで比較する（null/undefinedポインタへの.__arrアクセスによるTypeErrorを防ぎ、fat pointerは__arr+__idxで比較して異なる配列上の同一インデックスが等しくなるバグも防止）
                if (data.op == mir::MirBinaryOp::Eq) {
                    return "__cm_ptr_eq(" + lhs + ", " + rhs + ")";
                }
                if (data.op == mir::MirBinaryOp::Ne) {
                    return "!__cm_ptr_eq(" + lhs + ", " + rhs + ")";
                }
                // Lt/Gt/Le/Geは同一配列前提で__idxのみ比較
                if (data.op == mir::MirBinaryOp::Lt || data.op == mir::MirBinaryOp::Gt ||
                    data.op == mir::MirBinaryOp::Le || data.op == mir::MirBinaryOp::Ge) {
                    return "(" + lhs + ".__idx " + op + " " + rhs + ".__idx)";
                }
            }

            // 文字列の順序比較: JSの素の<はUTF-16コード単位順で、非BMP文字（サロゲートペア）の順序が
            // LLVM系ランタイムのUTF-8バイト順（=コードポイント順）と食い違うため、コードポイント比較ヘルパーを通す。
            // Eq/Neは両表現で結果が一致するため従来どおり
            if (data.op == mir::MirBinaryOp::Lt || data.op == mir::MirBinaryOp::Gt ||
                data.op == mir::MirBinaryOp::Le || data.op == mir::MirBinaryOp::Ge) {
                auto is_string_type = [](const hir::TypePtr& t) {
                    return t && (t->kind == TypeKind::String || t->kind == TypeKind::CString);
                };
                if (is_string_type(lhsType) || is_string_type(rhsType)) {
                    return "(__cm_str_cmp(" + lhs + ", " + rhs + ") " + op + " 0)";
                }
            }

            // 配列・構造体の比較には深い比較を使用
            if (data.op == mir::MirBinaryOp::Eq || data.op == mir::MirBinaryOp::Ne) {
                if (lhsType &&
                    (lhsType->kind == TypeKind::Array || lhsType->kind == TypeKind::Struct)) {
                    std::string check = "__cm_deep_equal(" + lhs + ", " + rhs + ")";
                    if (data.op == mir::MirBinaryOp::Ne) {
                        return "!" + check;
                    }
                    return check;
                }
            }

            // 符号なし型の判定（シフト・ラップアラウンドのセマンティクス切り替え用）
            auto is_unsigned_int = [](const hir::TypePtr& t) {
                if (!t)
                    return false;
                return t->kind == TypeKind::UTiny || t->kind == TypeKind::UShort ||
                       t->kind == TypeKind::UInt || t->kind == TypeKind::ULong ||
                       t->kind == TypeKind::USize;
            };
            const bool uns = is_unsigned_int(data.result_type) || is_unsigned_int(lhsType) ||
                             is_unsigned_int(rhsType);

            // 整数除算・剰余: ゼロ除算は実行時エラー、除算はMath.truncで整数化。
            // result_typeが無い場合（文字列補間式のパース経由等）はオペランド型から整数演算かどうかを判定する
            const bool int_operands =
                lhsType && lhsType->is_integer() && rhsType && rhsType->is_integer();
            const bool int_divmod = (data.result_type && data.result_type->is_integer()) ||
                                    (!data.result_type && int_operands);
            auto is_pre64 = [](const hir::TypePtr& t) {
                return t && (t->kind == TypeKind::Long || t->kind == TypeKind::ULong ||
                             t->kind == TypeKind::ISize || t->kind == TypeKind::USize);
            };
            const bool divmod_wide64 =
                is_pre64(data.result_type) || is_pre64(lhsType) || is_pre64(rhsType);
            if ((data.op == mir::MirBinaryOp::Div || data.op == mir::MirBinaryOp::Mod) &&
                int_divmod && !divmod_wide64) {
                // 符号混在（いずれかが符号なし）はLLVMのudiv/urem相当: 両辺を>>>0でuint32へ再解釈してから演算する
                std::string div_lhs = uns ? "(" + lhs + " >>> 0)" : lhs;
                std::string div_rhs = uns ? "(" + rhs + " >>> 0)" : rhs;
                std::string safe_rhs =
                    "((" + div_rhs +
                    ") || (() => { throw new Error(\"integer division by zero\"); })())";
                if (data.op == mir::MirBinaryOp::Div) {
                    std::string quot = "__cm_trunc(" + div_lhs + " / " + safe_rhs + ")";
                    // 符号付きは|0で32bitへラップし、INT_MIN/-1をLLVM系バックエンドの確定値INT_MINへ揃える（型域外の2147483648を出さない）。符号なしは2^31以上の商が負値化するため適用しない
                    return uns ? quot : "(" + quot + " | 0)";
                }
                return "(" + div_lhs + " % " + safe_rhs + ")";
            }

            // 64ビット整数のビット演算はBigIntで行う。
            // JSのビット演算子（>> >>> << & | ^）は32ビット固定のため、long/ulongではシフト量>=32やbit32以上のマスクが壊れる（精度はNumberの53bitに制限される点は従来どおり）
            auto is_64bit_int = [](const hir::TypePtr& t) {
                if (!t)
                    return false;
                return t->kind == TypeKind::Long || t->kind == TypeKind::ULong ||
                       t->kind == TypeKind::ISize || t->kind == TypeKind::USize;
            };
            const bool wide64 =
                is_64bit_int(data.result_type) || is_64bit_int(lhsType) || is_64bit_int(rhsType);
            // 64ビット整数演算はBigIntで実行する（H5）。値はBigIntのまま保持し、
            // 結果はasIntN/asUintN(64)でLLVM系のラップ挙動へ揃える。
            // Number混在（len()等の戻り・32bit値）は__cm_bigの冪等変換で吸収する
            if (wide64) {
                const std::string reinterpret = uns ? "BigInt.asUintN" : "BigInt.asIntN";
                const std::string blhs = "__cm_big(" + lhs + ")";
                const std::string brhs = "__cm_big(" + rhs + ")";
                switch (data.op) {
                    case mir::MirBinaryOp::Add:
                    case mir::MirBinaryOp::Sub:
                    case mir::MirBinaryOp::Mul:
                        return reinterpret + "(64, (" + blhs + " " + op + " " + brhs + "))";
                    case mir::MirBinaryOp::Div:
                    case mir::MirBinaryOp::Mod: {
                        // BigIntの/はゼロ方向切り捨てでLLVMのsdiv/srem一致。ゼロ除算は明示エラー。
                        // 符号なしはLLVMのudiv/urem相当としてオペランドをasUintN(64)で符号なし再解釈してから演算する（結果のみの再解釈では2^63以上のulong/usizeが-1n/2n=0nのように誤る）
                        const std::string dlhs = uns ? "BigInt.asUintN(64, " + blhs + ")" : blhs;
                        const std::string drhs = uns ? "BigInt.asUintN(64, " + brhs + ")" : brhs;
                        std::string safe_rhs =
                            "((" + drhs +
                            ") || (() => { throw new Error(\"integer division by zero\"); })())";
                        return reinterpret + "(64, (" + dlhs + " " + op + " " + safe_rhs + "))";
                    }
                    case mir::MirBinaryOp::Shr:
                        // シフト量は幅-1でマスク（V8のmod幅意味論。BigIntシフトはマスクされないため明示する）
                        return reinterpret + "(64, " + reinterpret + "(64, " + blhs + ") >> ((" +
                               brhs + ") & 63n))";
                    case mir::MirBinaryOp::Shl:
                        return reinterpret + "(64, " + blhs + " << ((" + brhs + ") & 63n))";
                    case mir::MirBinaryOp::BitAnd:
                        return reinterpret + "(64, " + blhs + " & " + brhs + ")";
                    case mir::MirBinaryOp::BitOr:
                        return reinterpret + "(64, " + blhs + " | " + brhs + ")";
                    case mir::MirBinaryOp::BitXor:
                        return reinterpret + "(64, " + blhs + " ^ " + brhs + ")";
                    case mir::MirBinaryOp::Eq:
                        // 両辺をBigInt化し64bit幅へ符号再解釈して比較する
                        // （ulong比較で-1リテラルが18446744073709551615と等価になるLLVM挙動へ一致）
                        return "(" + reinterpret + "(64, " + blhs + ") === " + reinterpret +
                               "(64, " + brhs + "))";
                    case mir::MirBinaryOp::Ne:
                        return "(" + reinterpret + "(64, " + blhs + ") !== " + reinterpret +
                               "(64, " + brhs + "))";
                    case mir::MirBinaryOp::Lt:
                    case mir::MirBinaryOp::Le:
                    case mir::MirBinaryOp::Gt:
                    case mir::MirBinaryOp::Ge:
                        // 順序比較も符号再解釈で正規化（unsignedはult相当）
                        return "(" + reinterpret + "(64, " + blhs + ") " + op + " " + reinterpret +
                               "(64, " + brhs + "))";
                    default:
                        break;
                }
            }

            // float（f32）の算術はステップ毎にMath.froundで32bit精度へ丸める（
            // 素のJS演算はdouble精度のため、2^24+1の和や0.1+0.2・1/3がLLVM系のfloat演算結果と分裂していた）
            if (data.result_type && data.result_type->kind == TypeKind::Float &&
                (data.op == mir::MirBinaryOp::Add || data.op == mir::MirBinaryOp::Sub ||
                 data.op == mir::MirBinaryOp::Mul || data.op == mir::MirBinaryOp::Div ||
                 data.op == mir::MirBinaryOp::Mod)) {
                return "Math.fround(" + lhs + " " + op + " " + rhs + ")";
            }

            // 右シフト: JSの >> はint32の算術シフトのため、符号なし型は >>> を使う
            if (data.op == mir::MirBinaryOp::Shr && uns) {
                return "(" + lhs + " >>> " + rhs + ")";
            }

            // 比較: 符号混在（いずれかが符号なし）の32bit整数比較はLLVMのicmp ult相当。
            // JSの数値比較は符号付きのままなので、両辺を>>>0でuint32へ再解釈して比較する（64bit経路は上のBigInt.asUintNで正規化済み）
            if (uns && int_operands &&
                (data.op == mir::MirBinaryOp::Eq || data.op == mir::MirBinaryOp::Ne ||
                 data.op == mir::MirBinaryOp::Lt || data.op == mir::MirBinaryOp::Le ||
                 data.op == mir::MirBinaryOp::Gt || data.op == mir::MirBinaryOp::Ge)) {
                return "((" + lhs + " >>> 0) " + op + " (" + rhs + " >>> 0))";
            }

            // 32ビット整数演算のオーバーフロー処理
            // JSは64ビット浮動小数点数のため、int/uint型の演算で32ビットラップアラウンドが必要。
            // result_typeが無い場合はオペランド型で判定する
            const hir::TypePtr& wrap_type =
                data.result_type ? data.result_type : (lhsType ? lhsType : rhsType);
            if (wrap_type && wrap_type->is_int32()) {
                const bool result_unsigned = is_unsigned_int(wrap_type);
                // 乗算: Math.imul を使用（32ビット整数乗算）
                if (data.op == mir::MirBinaryOp::Mul) {
                    std::string mul = "Math.imul(" + lhs + ", " + rhs + ")";
                    // uintは符号なし32ビットへ再解釈
                    return result_unsigned ? "(" + mul + " >>> 0)" : mul;
                }
                // 加算/減算: 32ビットに切り捨て（uintは >>> 0 で符号なし化）
                if (data.op == mir::MirBinaryOp::Add || data.op == mir::MirBinaryOp::Sub) {
                    if (result_unsigned) {
                        return "((" + lhs + " " + op + " " + rhs + ") >>> 0)";
                    }
                    return "((" + lhs + " " + op + " " + rhs + ")|0)";
                }
                // 左シフト: uintは符号なし32ビットへ再解釈
                if (data.op == mir::MirBinaryOp::Shl && result_unsigned) {
                    return "((" + lhs + " << " + rhs + ") >>> 0)";
                }
                // ビット演算: JSの|&^はToInt32で符号付き32ビットになるため、uintは>>>0で符号なし化
                // （0xFE<<24を含むOR結果が負値になりnativeの4277009103と分裂していた）
                if ((data.op == mir::MirBinaryOp::BitOr || data.op == mir::MirBinaryOp::BitAnd ||
                     data.op == mir::MirBinaryOp::BitXor) &&
                    result_unsigned) {
                    return "((" + lhs + " " + op + " " + rhs + ") >>> 0)";
                }
            }

            return "(" + lhs + " " + op + " " + rhs + ")";
        }

        case mir::MirRvalue::UnaryOp: {
            const auto& data = std::get<mir::MirRvalue::UnaryOpData>(rvalue.data);
            std::string operand = emitOperand(*data.operand, func);
            // Neg/BitNotの結果型は被演算子の型と同じため、ラップ幅は被演算子の型で決める
            return emitUnaryExpr(data.op, operand, getOperandType(*data.operand, func));
        }

        case mir::MirRvalue::Aggregate: {
            const auto& data = std::get<mir::MirRvalue::AggregateData>(rvalue.data);
            switch (data.kind.type) {
                case mir::AggregateKind::Array: {
                    std::string result = "[";
                    for (size_t i = 0; i < data.operands.size(); ++i) {
                        if (i > 0)
                            result += ", ";
                        result += emitOperand(*data.operands[i], func);
                    }
                    return result + "]";
                }
                case mir::AggregateKind::Struct: {
                    // 構造体のフィールドを検索
                    auto it = struct_map_.find(data.kind.name);
                    if (it != struct_map_.end() && it->second) {
                        std::string result = "{ ";
                        for (size_t i = 0;
                             i < data.operands.size() && i < it->second->fields.size(); ++i) {
                            if (i > 0)
                                result += ", ";
                            result +=
                                formatStructFieldKey(*it->second, it->second->fields[i].name) +
                                ": " + emitOperand(*data.operands[i], func);
                        }
                        return result + " }";
                    }
                    return "{}";
                }
                case mir::AggregateKind::Tuple: {
                    std::string result = "[";
                    for (size_t i = 0; i < data.operands.size(); ++i) {
                        if (i > 0)
                            result += ", ";
                        result += emitOperand(*data.operands[i], func);
                    }
                    return result + "]";
                }
            }
            break;
        }

        case mir::MirRvalue::Ref: {
            const auto& data = std::get<mir::MirRvalue::RefData>(rvalue.data);
            // 配列要素へのRef（&arr[i]）→ ポインタオブジェクト {__arr, __idx}
            if (!data.place.projections.empty()) {
                const auto& lastProj = data.place.projections.back();
                if (lastProj.kind == mir::ProjectionKind::Index) {
                    hir::TypePtr baseType;
                    std::string base = emitRefBase(data.place, func, baseType);
                    return "{__arr: " + base +
                           ", __idx: " + emitIndexLocal(lastProj.index_local, func) + "}";
                }
            }
            // 構造体フィールドへのRef（&p.x）→ {__arr: 親オブジェクト, __idx: "フィールド名"}
            // 文字列キーでも obj[key] で読み書きできるため、配列要素ポインタと同一のデリファレンス経路（.__arr[.__idx]）がそのまま機能する
            if (!data.place.projections.empty() &&
                data.place.projections.back().kind == mir::ProjectionKind::Field) {
                hir::TypePtr currentType;
                std::string base = emitRefBase(data.place, func, currentType);
                // 最後のFieldはキーとして返す
                const auto& lastProj = data.place.projections.back();
                if (currentType && currentType->kind == TypeKind::Struct) {
                    const auto* st = findStructDef(*currentType);
                    if (st && lastProj.field_id < st->fields.size()) {
                        return "{__arr: " + base + ", __idx: \"" +
                               sanitizeIdentifier(st->fields[lastProj.field_id].name) + "\"}";
                    }
                }
            }
            if (boxed_locals_.count(data.place.local)) {
                // boxed変数へのRef → {__arr: boxed_wrapper, __idx: 0} boxed変数は[value]形式なので.__arr[.__idx] = [value][0] = valueで正しく動作
                return "{__arr: " + getLocalVarName(func, data.place.local) + ", __idx: 0}";
            }
            return getLocalVarName(func, data.place.local);
        }

        case mir::MirRvalue::Cast: {
            const auto& data = std::get<mir::MirRvalue::CastData>(rvalue.data);
            std::string operand = emitOperand(*data.operand, func);

            // インターフェースupcast（MIRのiface_upcast構築物）: {data, vtable}のfatオブジェクトを構築する。
            // ポインタupcastは既存ストレージを指すためdataは同一オブジェクト参照のまま包む。
            // 値upcast（boxed）はネイティブがペイロードをヒープへ複製して包むため、JSも値コピーを包む（再利用されるリテラル一時を参照のまま包むと、ループで作った全interface値が同じdataを共有する）
            if (!data.iface_concrete.empty() && data.target_type) {
                std::string ifaceName = data.target_type->name;
                if (data.iface_from_pointer && data.target_type->element_type) {
                    ifaceName = data.target_type->element_type->name;
                }
                std::string vtableName = sanitizeIdentifier(data.iface_concrete) + "_" +
                                         sanitizeIdentifier(ifaceName) + "_vtable";
                std::string payload = operand;
                if (!data.iface_from_pointer && data.iface_boxed) {
                    payload = storedValueCopyExpr(getOperandType(*data.operand, func), operand);
                }
                return "{ data: " + payload + ", vtable: " + vtableName + " }";
            }

            // ユニオン型の実行時型判別 (expr is Type):
            // タグ付き表現（{field0: tag, field1: value}）はタグ比較で判別する（構造体同士の変種も判別可能）。移行期の生値はtypeofへフォールバック
            if (data.check_only) {
                if (data.target_type) {
                    // typedef名（IU等）のままではタグ計算が-1になり常にfalseへ落ちるため実体解決してから判定する
                    hir::TypePtr srcUnion = resolveUnionAlias(getOperandType(*data.operand, func));
                    int expected_tag = computeUnionTag(srcUnion, data.target_type);
                    std::string typeof_check;
                    if (data.target_type->kind == TypeKind::String) {
                        typeof_check = "(typeof u === \"string\")";
                    } else if (data.target_type->is_integer() || data.target_type->is_floating()) {
                        typeof_check = "(typeof u === \"number\")";
                    } else if (data.target_type->kind == TypeKind::Bool) {
                        typeof_check = "(typeof u === \"boolean\")";
                    } else {
                        typeof_check = "(typeof u === \"object\" && u !== null)";
                    }
                    return "((u) => " + unionBoxedCheck("u") +
                           " ? (u.field0 === " + std::to_string(expected_tag) +
                           ") : " + typeof_check + ")(" + operand + ")";
                }
                return "false";
            }

            // ユニオン変換:
            //   構築（T → Union）: タグ付き表現 {field0: tag, field1: value} で包む
            //   取り出し（Union as T）: タグ検査 + field1参照（生値はtypeofフォールバック）
            {
                // 構築/取り出しの判定もtypedef名を実体解決してから行う（is判定と同一基準）
                hir::TypePtr srcType = resolveUnionAlias(getOperandType(*data.operand, func));
                hir::TypePtr tgtResolved = resolveUnionAlias(data.target_type);
                if (tgtResolved && tgtResolved->kind == TypeKind::Union &&
                    (!srcType || srcType->kind != TypeKind::Union)) {
                    // ユニオン構築: 変種タグを付けてbox化する。
                    // ペイロードはネイティブと同じく値として複製して包む（再利用されるリテラル一時を参照のまま包むと、ループで作った全ユニオン値が同じペイロードを共有する）
                    int tag = computeUnionTag(tgtResolved, srcType);
                    if (tag >= 0) {
                        return "{ field0: " + std::to_string(tag) +
                               ", field1: " + storedValueCopyExpr(srcType, operand) + " }";
                    }
                    // タグ不明（型情報欠落）は従来どおり生値
                    return operand;
                }
                if (srcType && srcType->kind == TypeKind::Union && data.target_type &&
                    data.target_type->kind != TypeKind::Union) {
                    int expected_tag = computeUnionTag(srcType, data.target_type);
                    std::string typeof_name;
                    std::string conv_prefix;
                    std::string conv_suffix;
                    if (data.target_type->kind == TypeKind::String) {
                        typeof_name = "string";
                    } else if (data.target_type->is_integer()) {
                        typeof_name = "number";
                        conv_prefix = "__cm_trunc(";
                        conv_suffix = ")";
                    } else if (data.target_type->is_floating()) {
                        typeof_name = "number";
                    } else if (data.target_type->kind == TypeKind::Bool) {
                        typeof_name = "boolean";
                        conv_prefix = "Boolean(";
                        conv_suffix = ")";
                    }
                    const std::string fail =
                        "{ console.log(\"invalid union cast: active variant does not match "
                        "target type\"); ((typeof process !== \"undefined\") ? process.exit(1) "
                        ": (() => { throw new Error(\"invalid union cast\"); })()); }";
                    std::string boxed_branch =
                        "(() => { if (v.field0 !== " + std::to_string(expected_tag) + ") " + fail +
                        " return " + conv_prefix + "v.field1" + conv_suffix + "; })()";
                    std::string raw_branch;
                    if (!typeof_name.empty()) {
                        raw_branch = "(() => { if (!(typeof v === \"" + typeof_name + "\" || (\"" +
                                     typeof_name +
                                     "\" === \"number\" && typeof v === \"bigint\"))) " + fail +
                                     " return " + conv_prefix + "v" + conv_suffix + "; })()";
                    } else {
                        // 構造体変種等: 生値はtypeofで判別できないため無検査で通す
                        raw_branch = "v";
                    }
                    // TS出力: union値（タグ付きオブジェクト or 生値）を受けるため引数はany注釈にする
                    std::string vParam = options_.emitTypeScript ? "(v: any)" : "(v)";
                    return "(" + vParam + " => " + unionBoxedCheck("v") + " ? " + boxed_branch +
                           " : " + raw_branch + ")(" + operand + ")";
                }
            }

            // 型変換
            if (data.target_type) {
                // 64bit整数（BigInt）→浮動小数はNumberへ変換する（H5。素通しだとBigInt演算に混入）
                if (data.target_type->is_floating()) {
                    const bool to_f32 = data.target_type->kind == TypeKind::Float;
                    hir::TypePtr fsrc = getOperandType(*data.operand, func);
                    if (fsrc && (fsrc->kind == TypeKind::ULong || fsrc->kind == TypeKind::USize)) {
                        // 符号なし64bitはasUintNで符号なし再解釈してから変換する（LLVMのuitofp相当。素のNumber()だと-1nが-1になりulong max as doubleが2^64でなく-1になる）
                        const std::string num =
                            "Number(BigInt.asUintN(64, __cm_big(" + operand + ")))";
                        return to_f32 ? "Math.fround(" + num + ")" : num;
                    }
                    if (fsrc && (fsrc->kind == TypeKind::Long || fsrc->kind == TypeKind::ISize)) {
                        const std::string num = "Number(" + operand + ")";
                        return to_f32 ? "Math.fround(" + num + ")" : num;
                    }
                    // boolソースは0/1の数値へ変換する（素通しだとJSのtrue/falseのまま残り、bool as doubleの表示が1でなくtrueになる）
                    if (fsrc && fsrc->kind == TypeKind::Bool) {
                        return "((" + operand + ") ? 1 : 0)";
                    }
                    // floatターゲットへの数値変換は32bit精度へ丸める（double→float縮小やint→floatが素通りしていた）
                    if (to_f32 && (!fsrc || fsrc->is_integer() || fsrc->is_floating() ||
                                   fsrc->kind == TypeKind::Char)) {
                        return "Math.fround(" + operand + ")";
                    }
                }
                if (data.target_type->is_integer() || data.target_type->kind == TypeKind::Char) {
                    // M9: 範囲外float→intはバックエンドで挙動が分裂していたため、
                    // LLVM系のfptosi.sat/fptoui.satと同じ飽和（範囲外はclamp、NaNは0）に統一する
                    // charは符号なし8bit整数（0..255）としてutinyと同じラップ・飽和を適用する
                    hir::TypePtr src_type = getOperandType(*data.operand, func);
                    if (src_type && src_type->is_floating()) {
                        const char* min_lit = "-2147483648";
                        const char* max_lit = "2147483647";
                        switch (data.target_type->kind) {
                            case TypeKind::Tiny:
                                min_lit = "-128";
                                max_lit = "127";
                                break;
                            case TypeKind::UTiny:
                            case TypeKind::Char:
                                min_lit = "0";
                                max_lit = "255";
                                break;
                            case TypeKind::Short:
                                min_lit = "-32768";
                                max_lit = "32767";
                                break;
                            case TypeKind::UShort:
                                min_lit = "0";
                                max_lit = "65535";
                                break;
                            case TypeKind::UInt:
                                min_lit = "0";
                                max_lit = "4294967295";
                                break;
                            case TypeKind::Long:
                            case TypeKind::ISize:
                                min_lit = "-9223372036854775808";
                                max_lit = "9223372036854775807";
                                break;
                            case TypeKind::ULong:
                            case TypeKind::USize:
                                min_lit = "0";
                                max_lit = "18446744073709551615";
                                break;
                            default:
                                break;
                        }
                        std::string vp = options_.emitTypeScript ? "(v: number)" : "(v)";
                        const bool tgt64 = data.target_type->kind == TypeKind::Long ||
                                           data.target_type->kind == TypeKind::ULong ||
                                           data.target_type->kind == TypeKind::ISize ||
                                           data.target_type->kind == TypeKind::USize;
                        if (tgt64) {
                            // 64bitターゲットはBigIntで返す（H5）。NaNは0n。
                            // clampはBigInt空間で行う（Number空間ではmax_litが2^63/2^64へ丸まり境界値が値域外になる）。
                            // ±InfinityはBigInt()が例外を投げるため明示分岐で飽和させる
                            return "(" + vp + " => { const t = __cm_trunc(v); " +
                                   "if (Number.isNaN(t)) return 0n; " +
                                   "if (!Number.isFinite(t)) return t > 0 ? " + max_lit + "n : (" +
                                   min_lit + "n); " + "const b = BigInt(t); " + "return b > " +
                                   max_lit + "n ? " + max_lit + "n : (b < (" + min_lit + "n) ? (" +
                                   min_lit + "n) : b); })(" + operand + ")";
                        }
                        return "(" + vp +
                               " => { const t = __cm_trunc(v); return Number.isNaN(t) ? 0 : "
                               "Math.min(" +
                               max_lit + ", Math.max(" + min_lit + ", t)); })(" + operand + ")";
                    }
                    // 整数→整数: ビット幅・符号のラップをLLVMのtrunc/ビット再解釈と一致させる。
                    // 32ビット以下はJSのビット演算（ToInt32/ToUint32）が正確な2の補数ラップを行う。
                    // 64ビット（long/ulong）はBigInt表現（H5）: ソースが64bitの場合は一旦
                    // asIntN(32)等で正確に縮めてからNumberへ、ターゲットが64bitはBigInt化する
                    if (src_type && (src_type->is_integer() || src_type->kind == TypeKind::Char)) {
                        const bool src64 =
                            src_type->kind == TypeKind::Long || src_type->kind == TypeKind::ULong ||
                            src_type->kind == TypeKind::ISize || src_type->kind == TypeKind::USize;
                        const std::string big_src = "__cm_big(" + operand + ")";
                        switch (data.target_type->kind) {
                            case TypeKind::Tiny:
                                if (src64) {
                                    return "Number(BigInt.asIntN(8, " + big_src + "))";
                                }
                                return "((" + operand + ") << 24 >> 24)";
                            case TypeKind::UTiny:
                            case TypeKind::Char:
                                if (src64) {
                                    return "Number(BigInt.asUintN(8, " + big_src + "))";
                                }
                                return "((" + operand + ") & 0xFF)";
                            case TypeKind::Short:
                                if (src64) {
                                    return "Number(BigInt.asIntN(16, " + big_src + "))";
                                }
                                return "((" + operand + ") << 16 >> 16)";
                            case TypeKind::UShort:
                                if (src64) {
                                    return "Number(BigInt.asUintN(16, " + big_src + "))";
                                }
                                return "((" + operand + ") & 0xFFFF)";
                            case TypeKind::Int:
                                if (src64) {
                                    return "Number(BigInt.asIntN(32, " + big_src + "))";
                                }
                                return "((" + operand + ") | 0)";
                            case TypeKind::UInt:
                                if (src64) {
                                    return "Number(BigInt.asUintN(32, " + big_src + "))";
                                }
                                return "((" + operand + ") >>> 0)";
                            case TypeKind::Long:
                            case TypeKind::ISize:
                                return "BigInt.asIntN(64, " + big_src + ")";
                            case TypeKind::ULong:
                            case TypeKind::USize:
                                return "BigInt.asUintN(64, " + big_src + ")";
                            default:
                                break;
                        }
                    }
                    return "__cm_trunc(" + operand + ")";
                } else if (data.target_type->kind == TypeKind::Bool) {
                    // as boolは(x != 0)として評価する（LLVM系・MIR定数畳み込みと同じ意味論）。
                    // 浮動小数ソースはBoolean()だとNaNがfalseになりLLVM系（非順序比較でtrue）と分裂するため、Cmの!=と同じ!== 0で判定する
                    hir::TypePtr bool_src = getOperandType(*data.operand, func);
                    if (bool_src && bool_src->is_floating()) {
                        return "((" + operand + ") !== 0)";
                    }
                    return "Boolean(" + operand + ")";
                } else if (data.target_type->kind == TypeKind::String) {
                    return "String(" + operand + ")";
                } else if (data.target_type->kind == TypeKind::Interface) {
                    // インターフェースへのキャスト: {data, vtable} オブジェクトを作成
                    hir::TypePtr sourceType = getOperandType(*data.operand, func);
                    if (sourceType && sourceType->kind == TypeKind::Struct) {
                        std::string vtableName = sanitizeIdentifier(sourceType->name) + "_" +
                                                 sanitizeIdentifier(data.target_type->name) +
                                                 "_vtable";
                        return "{ data: " + operand + ", vtable: " + vtableName + " }";
                    } else if (sourceType && sourceType->kind == TypeKind::Interface) {
                        // Interface -> Interfaceすでにあるvtableを使うか、動的解決が必要だが、現在はそのまま返す
                        return operand;
                    }
                    // ソース型が不明またはプリミティブの場合（基本的にはStruct -> Interfaceを想定）
                    // プリミティブの実装（impl int for Interface等）の場合も考慮が必要だが、現状はStructのみ対応
                }
            }
            return operand;
        }

        case mir::MirRvalue::FormatConvert: {
            const auto& data = std::get<mir::MirRvalue::FormatConvertData>(rvalue.data);
            std::string operand = emitOperand(*data.operand, func);

            // char型の場合、format_specが空なら'c'を使用
            std::string spec = data.format_spec;
            if (spec.empty() && data.operand) {
                // オペランドの型をチェック
                if (data.operand->kind == mir::MirOperand::Copy ||
                    data.operand->kind == mir::MirOperand::Move) {
                    const auto& place = std::get<mir::MirPlace>(data.operand->data);
                    if (place.local < func.locals.size()) {
                        const auto& local = func.locals[place.local];
                        if (local.type && local.type->kind == ast::TypeKind::Char) {
                            spec = "c";  // char型は文字として出力
                        }
                    }
                }
            }

            // 浮動小数の値は静的型でタグ付けして渡す（float系はspec無し表示をf32最短表現にし、double系は整数値でも精度指定を適用する）
            if (data.operand) {
                operand = tagFormatFloatArg(*data.operand, func, operand);
            }
            return "__cm_format(" + operand + ", \"" + spec + "\")";
        }
    }
    return "undefined";
}

std::string JSCodeGen::emitOperand(const mir::MirOperand& operand, const mir::MirFunction& func) {
    switch (operand.kind) {
        case mir::MirOperand::Move:
        case mir::MirOperand::Copy: {
            const auto& place = std::get<mir::MirPlace>(operand.data);
            if (place.projections.empty()) {
                auto it = inline_values_.find(place.local);
                if (it != inline_values_.end()) {
                    return it->second;
                }
            }
            return emitPlace(place, func);
        }
        case mir::MirOperand::Constant: {
            const auto& constant = std::get<mir::MirConstant>(operand.data);
            return emitConstant(constant);
        }
        case mir::MirOperand::FunctionRef: {
            const auto& funcName = std::get<std::string>(operand.data);
            return sanitizeIdentifier(funcName);
        }
    }
    return "undefined";
}

// ラムダ関数参照時にキャプチャ変数をバインドする
std::string JSCodeGen::emitLambdaRef(const std::string& funcName, const mir::MirFunction& func,
                                     const std::vector<mir::LocalId>& capturedLocals) {
    std::string safeName = sanitizeIdentifier(funcName);
    if (capturedLocals.empty()) {
        return safeName;
    }
    // キャプチャ変数をbindでバインド。
    // 定数畳み込み等でローカル宣言が省略された変数（inline_values_）は
    // インライン値を直接バインドする（従来は存在しない変数名を参照しReferenceErrorになっていた）
    std::string boundCall = safeName + ".bind(null";
    for (auto capturedId : capturedLocals) {
        auto it = inline_values_.find(capturedId);
        if (it != inline_values_.end()) {
            boundCall += ", " + it->second;
        } else {
            boundCall += ", " + getLocalVarName(func, capturedId);
        }
    }
    boundCall += ")";
    return boundCall;
}

// 構造体Copyオペランド用のクローン付き出力
std::string JSCodeGen::emitOperandWithClone(const mir::MirOperand& operand,
                                            const mir::MirFunction& func) {
    if (operand.kind == mir::MirOperand::Copy || operand.kind == mir::MirOperand::Move) {
        const auto& place = std::get<mir::MirPlace>(operand.data);
        // Copy対象のplaceが固定長配列値になるか（Index/Deref射影を型で辿る）。
        // 固定長配列は値セマンティクスのため、JS配列の参照共有を__cm_cloneで断つ
        // （int[3] x = y; や int[3] b = a[1]; の部分配列取り出しがLLVM系のコピーと分裂していた）。
        // スライス（未サイズArray）は参照セマンティクスなのでクローンしない
        auto copies_fixed_array = [&]() {
            if (operand.kind != mir::MirOperand::Copy || place.local >= func.locals.size()) {
                return false;
            }
            ast::TypePtr t = func.locals[place.local].type;
            for (const auto& proj : place.projections) {
                if (!t) {
                    return false;
                }
                if (proj.kind == mir::ProjectionKind::Index && t->kind == ast::TypeKind::Array) {
                    t = t->element_type;
                } else if (proj.kind == mir::ProjectionKind::Deref &&
                           t->kind == ast::TypeKind::Pointer) {
                    t = t->element_type;
                } else {
                    return false;  // Field等は従来挙動を維持
                }
            }
            return t && t->kind == ast::TypeKind::Array && t->array_size.has_value();
        };
        // 固定長配列の値コピー式。インターフェース値を含む配列は型駆動コピーにして、要素のfatオブジェクトのdataを共有する。
        // __cm_cloneはペイロードまで深複製するため、配列のコピー後に要素経由のselfへの変異がLLVM系と分裂する
        auto fixed_array_copy = [&](const ast::TypePtr& array_type,
                                    const std::string& expr) -> std::string {
            std::unordered_set<std::string> visiting;
            if (typeHoldsInterfaceValue(array_type, visiting)) {
                return structCopyExprFor(array_type, expr);
            }
            return "__cm_clone(" + expr + ")";
        };
        if (place.projections.empty()) {
            auto it = inline_values_.find(place.local);
            if (it != inline_values_.end()) {
                if (operand.kind == mir::MirOperand::Copy && place.local < func.locals.size()) {
                    const auto& local = func.locals[place.local];
                    if (local.type && local.type->kind == ast::TypeKind::Struct &&
                        !structIsForeignObject(local.type->name)) {
                        // 型駆動コピー: スライスフィールドは共有・固定長配列は深複製
                        return structCopyExprFor(local.type, it->second);
                    }
                }
                if (copies_fixed_array()) {
                    return fixed_array_copy(func.locals[place.local].type, it->second);
                }
                return it->second;
            }
        }
        // Deref/Index射影付きMoveは移動元（ポインタの指し先・配列要素スロット）が生存し続けるため、構造体値はCopy同様に集約コピーが必要（
        // `T x = self` はselfの最終使用としてMove(Deref(selfポインタ))に低下し、素通りするとxがselfをエイリアスしてcloneがselfを書き換えていた）
        const bool projected_move =
            operand.kind == mir::MirOperand::Move && !place.projections.empty();
        if (operand.kind == mir::MirOperand::Copy || projected_move) {
            std::string result = emitPlace(place, func);
            // コピー結果の最終型をIndex/Deref射影で辿る（Field等はnullptrとなり従来挙動を維持）
            ast::TypePtr final_type = nullptr;
            if (place.local < func.locals.size()) {
                final_type = func.locals[place.local].type;
                for (const auto& proj : place.projections) {
                    if (!final_type) {
                        break;
                    }
                    if (proj.kind == mir::ProjectionKind::Index &&
                        final_type->kind == ast::TypeKind::Array) {
                        final_type = final_type->element_type;
                    } else if (proj.kind == mir::ProjectionKind::Deref &&
                               final_type->kind == ast::TypeKind::Pointer) {
                        final_type = final_type->element_type;
                    } else {
                        final_type = nullptr;
                    }
                }
            }
            if (final_type && final_type->kind == ast::TypeKind::Struct &&
                !structIsForeignObject(final_type->name)) {
                // 型駆動コピー: スライスフィールドは共有・固定長配列は深複製。
                // selfのデリファレンス値使用（T x = self / return self。MIRではselfポインタ温存テンポラリ越しのコピー）もLLVM系と同じく集約コピーする（旧スキップはclone()合成のcloneResult = selfをエイリアス化させ、cloneがselfを書き換えていた）。
                // レシーバ・引数としてのself参照渡しはstatements側のstructArgNeedsClone（argIndex==0除外）が独立に維持するためここでは考慮不要
                return structCopyExprFor(final_type, result);
            }
            if (operand.kind == mir::MirOperand::Copy && copies_fixed_array() &&
                impl_self_sources_.count(place.local) == 0) {
                return fixed_array_copy(final_type, result);
            }
            return result;
        }
    }
    return emitOperand(operand, func);
}

std::string JSCodeGen::emitPlace(const mir::MirPlace& place, const mir::MirFunction& func) {
    std::string result = getLocalVarName(func, place.local);

    // ボックス化された変数の場合、[0]アクセスを追加（ただしRefの場合はemitRvalueで処理されるのでここではRead/Writeアクセス）
    if (boxed_locals_.count(place.local)) {
        result += "[0]";
    }

    // 現在の型を追跡（ネストしたフィールドアクセス用）
    hir::TypePtr currentType = nullptr;
    if (place.local < func.locals.size()) {
        currentType = func.locals[place.local].type;
    }

    // プロジェクション
    for (size_t pi = 0; pi < place.projections.size(); ++pi) {
        const auto& proj = place.projections[pi];
        switch (proj.kind) {
            case mir::ProjectionKind::Field: {
                // 構造体のフィールド名を取得
                if (currentType && currentType->kind == TypeKind::Struct) {
                    // ジェネリック構造体はfindStructDef内で$正準キーによる再検索を行う
                    const auto* mirStruct = findStructDef(*currentType);
                    if (mirStruct) {
                        if (proj.field_id < mirStruct->fields.size()) {
                            const auto& field_name = mirStruct->fields[proj.field_id].name;
                            if (mirStruct->is_css) {
                                result += "[" + formatStructFieldKey(*mirStruct, field_name) + "]";
                            } else {
                                result += "." + sanitizeIdentifier(field_name);
                            }
                            // 次のプロジェクション用に型を更新
                            currentType = mirStruct->fields[proj.field_id].type;
                            continue;
                        }
                    }
                }
                result += ".field" + std::to_string(proj.field_id);
                currentType = nullptr;  // 型不明
                break;
            }

            case mir::ProjectionKind::Index: {
                // インライン値がある場合はそれを使用（変数宣言がスキップされる場合があるため）
                std::string indexExpr;
                auto inlineIt = inline_values_.find(proj.index_local);
                if (inlineIt != inline_values_.end()) {
                    indexExpr = inlineIt->second;
                } else {
                    indexExpr = getLocalVarName(func, proj.index_local);
                }
                result += "[" + indexExpr + "]";
                // 配列のelement_typeに更新
                if (currentType && currentType->element_type) {
                    currentType = currentType->element_type;
                } else {
                    currentType = nullptr;
                }
                break;
            }

            case mir::ProjectionKind::Deref: {
                // ポインタ参照外し:
                // 注意: boxed変数の[0]はボックス解除（ポインタ値の取り出し）であって
                // デリファレンスではない。旧実装はboxedポインタのDerefをno-opにしていたため、int** 経由で付け替えた後の *p がポインタオブジェクトのまま読まれていた（ptr_double回帰）。boxed/非boxedとも同じ
                // ポインタ解決を適用する（resultは既にポインタ値になっている）
                if (currentType && currentType->kind == TypeKind::Pointer &&
                    currentType->element_type &&
                    currentType->element_type->kind != ast::TypeKind::Struct) {
                    // ポインタオブジェクト{__arr, __idx}のデリファレンス
                    std::string ptrExpr = result;
                    // 先読み: 次のプロジェクションがIndexの場合、複合変換
                    // ptr[Deref][Index(idx)] → ptr.__arr[ptr.__idx + idx]
                    if (pi + 1 < place.projections.size() &&
                        place.projections[pi + 1].kind == mir::ProjectionKind::Index) {
                        const auto& nextProj = place.projections[pi + 1];
                        std::string indexExpr;
                        auto inlineIt = inline_values_.find(nextProj.index_local);
                        if (inlineIt != inline_values_.end()) {
                            indexExpr = inlineIt->second;
                        } else {
                            indexExpr = getLocalVarName(func, nextProj.index_local);
                        }
                        // long・ulong・isize・usizeの添字はBigIntのため、Numberの__idxへ足す前にNumberへ揃える（混在はTypeErrorになる）
                        if (nextProj.index_local < func.locals.size()) {
                            const auto& indexType = func.locals[nextProj.index_local].type;
                            if (indexType && (indexType->kind == TypeKind::Long ||
                                              indexType->kind == TypeKind::ULong ||
                                              indexType->kind == TypeKind::ISize ||
                                              indexType->kind == TypeKind::USize)) {
                                indexExpr = "Number(" + indexExpr + ")";
                            }
                        }
                        result = ptrExpr + ".__arr[" + ptrExpr + ".__idx + " + indexExpr + "]";
                        // Indexプロジェクションを消費
                        ++pi;
                    } else {
                        result = ptrExpr + ".__arr[" + ptrExpr + ".__idx]";
                    }
                } else if (currentType && currentType->element_type &&
                           currentType->element_type->kind == ast::TypeKind::Struct) {
                    // 構造体ポインタ: オブジェクト直接参照ならno-op、ポインタオブジェクト（{__arr, __idx}: スライス要素ポインタ等）なら
                    // 指し先を取り出す（実行時判定の両対応）
                    result = "__cm_deref(" + result + ")";
                } else {
                    // その他: ボックス配列の[0]でアクセス
                    result += "[0]";
                }
                // ポインタのelement_typeに更新
                if (currentType && currentType->element_type) {
                    currentType = currentType->element_type;
                } else {
                    currentType = nullptr;
                }
                break;
            }
        }
    }

    return result;
}

std::string JSCodeGen::emitRefBase(const mir::MirPlace& place, const mir::MirFunction& func,
                                   hir::TypePtr& base_type) {
    std::string base = getLocalVarName(func, place.local);
    if (boxed_locals_.count(place.local)) {
        base += "[0]";
    }
    base_type = place.local < func.locals.size() ? func.locals[place.local].type : nullptr;
    for (size_t i = 0; i + 1 < place.projections.size(); ++i) {
        const auto& proj = place.projections[i];
        switch (proj.kind) {
            case mir::ProjectionKind::Deref: {
                if (!base_type || (base_type->kind != TypeKind::Pointer &&
                                   base_type->kind != TypeKind::Reference)) {
                    break;
                }
                // 構造体ポインタはemitPlaceと同じく__cm_derefで指し先を取り出す（オブジェクトの直接参照はそのまま、{__arr, __idx}のポインタオブジェクトは指し先の構造体になる）。
                // 配列等へのポインタは指し先の値そのものを保持するため何もしない
                if (base_type->element_type && base_type->element_type->kind == TypeKind::Struct) {
                    base = "__cm_deref(" + base + ")";
                }
                base_type = base_type->element_type;
                break;
            }
            case mir::ProjectionKind::Field: {
                const auto* st = (base_type && base_type->kind == TypeKind::Struct)
                                     ? findStructDef(*base_type)
                                     : nullptr;
                if (st && proj.field_id < st->fields.size()) {
                    base += "." + sanitizeIdentifier(st->fields[proj.field_id].name);
                    base_type = st->fields[proj.field_id].type;
                } else {
                    base_type = nullptr;
                }
                break;
            }
            case mir::ProjectionKind::Index: {
                base += "[" + emitIndexLocal(proj.index_local, func) + "]";
                base_type = base_type ? base_type->element_type : nullptr;
                break;
            }
        }
    }
    return base;
}

std::string JSCodeGen::emitIndexLocal(mir::LocalId index_local, const mir::MirFunction& func) {
    auto it = inline_values_.find(index_local);
    if (it != inline_values_.end()) {
        return it->second;
    }
    return getLocalVarName(func, index_local);
}

std::string JSCodeGen::emitConstant(const mir::MirConstant& constant) {
    // nullリテラル（Void型定数）はJSのnullとして出力
    if (constant.type && constant.type->kind == ast::TypeKind::Void) {
        return "null";
    }
    // long/ulong系はBigIntリテラル（123n）で出力する（H5。ulongは符号なし解釈）
    const bool is_wide64_const = constant.type && (constant.type->kind == ast::TypeKind::Long ||
                                                   constant.type->kind == ast::TypeKind::ULong ||
                                                   constant.type->kind == ast::TypeKind::ISize ||
                                                   constant.type->kind == ast::TypeKind::USize);
    const bool wide64_unsigned = constant.type && (constant.type->kind == ast::TypeKind::ULong ||
                                                   constant.type->kind == ast::TypeKind::USize);
    // float型定数は32bit精度へ丸めてから出力する（素のdouble桁のままだと後続のf32演算の基点が分裂する）
    const bool is_f32_const = constant.type && constant.type->kind == ast::TypeKind::Float;
    return std::visit(
        [is_wide64_const, wide64_unsigned, is_f32_const](auto&& val) -> std::string {
            using T = std::decay_t<decltype(val)>;
            if constexpr (std::is_same_v<T, std::monostate>) {
                return "undefined";
            } else if constexpr (std::is_same_v<T, bool>) {
                return val ? "true" : "false";
            } else if constexpr (std::is_same_v<T, int64_t>) {
                // 値駆動のBigInt化（H5）: 2^53以内はNumberのまま出力し、64bit演算側の
                // __cm_big冪等変換に委ねる（小さな64bit型付き定数が32bit文脈へ混入して
                // TypeErrorになるのを防ぐ）。精度が必要な2^53超と、ulong型の負値エンコード
                // （-1 = 18446744073709551615）のみBigIntリテラルにする
                constexpr int64_t kSafeMax = 9007199254740991LL;
                if (is_wide64_const && wide64_unsigned && val < 0) {
                    return std::to_string(static_cast<uint64_t>(val)) + "n";
                }
                if (val > kSafeMax || val < -kSafeMax) {
                    return "(" + std::to_string(val) + "n)";
                }
                return std::to_string(val);
            } else if constexpr (std::is_same_v<T, double>) {
                if (is_f32_const) {
                    // %.9gはf32のround-trip十分桁（値はf32へ丸めてから出力）
                    char fbuf[32];
                    std::snprintf(fbuf, sizeof(fbuf), "%.9g",
                                  static_cast<double>(static_cast<float>(val)));
                    return std::string(fbuf);
                }
                std::ostringstream oss;
                oss << std::setprecision(17) << val;
                return oss.str();
            } else if constexpr (std::is_same_v<T, char>) {
                // JSランタイムのchar表現は数値（文字コード）。文字列で出力すると
                // String.fromCharCode等の数値前提の処理がNaNになる
                return std::to_string(static_cast<int>(static_cast<unsigned char>(val)));
            } else if constexpr (std::is_same_v<T, std::string>) {
                return "\"" + escapeString(val) + "\"";
            } else {
                return "undefined";
            }
        },
        constant.value);
}

std::string JSCodeGen::emitBinaryOp(mir::MirBinaryOp op) {
    switch (op) {
        case mir::MirBinaryOp::Add:
            return "+";
        case mir::MirBinaryOp::Sub:
            return "-";
        case mir::MirBinaryOp::Mul:
            return "*";
        case mir::MirBinaryOp::Div:
            return "/";
        case mir::MirBinaryOp::Mod:
            return "%";
        case mir::MirBinaryOp::BitAnd:
            return "&";
        case mir::MirBinaryOp::BitOr:
            return "|";
        case mir::MirBinaryOp::BitXor:
            return "^";
        case mir::MirBinaryOp::Shl:
            return "<<";
        case mir::MirBinaryOp::Shr:
            return ">>";
        case mir::MirBinaryOp::Eq:
            return "===";
        case mir::MirBinaryOp::Ne:
            return "!==";
        case mir::MirBinaryOp::Lt:
            return "<";
        case mir::MirBinaryOp::Le:
            return "<=";
        case mir::MirBinaryOp::Gt:
            return ">";
        case mir::MirBinaryOp::Ge:
            return ">=";
        case mir::MirBinaryOp::And:
            return "&&";
        case mir::MirBinaryOp::Or:
            return "||";
    }
    return "?";
}

std::string JSCodeGen::emitUnaryOp(mir::MirUnaryOp op) {
    switch (op) {
        case mir::MirUnaryOp::Neg:
            return "-";
        case mir::MirUnaryOp::Not:
            return "!";
        case mir::MirUnaryOp::BitNot:
            return "~";
    }
    return "?";
}

std::string JSCodeGen::emitUnaryExpr(mir::MirUnaryOp op, const std::string& operand,
                                     const hir::TypePtr& operand_type) {
    const std::string sym = emitUnaryOp(op);
    // 論理否定はboolの!のままで正しい
    if (op == mir::MirUnaryOp::Not) {
        return sym + operand;
    }
    // 被演算子は括弧で包む（負の定数や負号で始まる式が直後に続くと--xの前置デクリメントとして解釈されるため）
    const std::string plain = sym + "(" + operand + ")";
    if (!operand_type) {
        return plain;
    }
    // 整数のNeg/BitNotは被演算子の型幅で2の補数ラップする（MIR定数畳み込みのeval_unary_op→normalize_intと同じ意味論）。
    // JSのNumber/BigIntの単項演算はラップしないため、正規化しないと-INT_MIN・-LONG_MINが正値へ漏れ、-uint・~uintが負値のまま残る
    switch (operand_type->kind) {
        case TypeKind::Long:
        case TypeKind::ISize:
            // 64bitはBigIntで演算してから64bit幅へ再解釈する（2^53以内の値はNumberのまま流れてくるため__cm_bigで吸収し、素の~によるToInt32の32bit切り詰めも避ける）
            return "BigInt.asIntN(64, " + sym + "__cm_big(" + operand + "))";
        case TypeKind::ULong:
        case TypeKind::USize:
            return "BigInt.asUintN(64, " + sym + "__cm_big(" + operand + "))";
        case TypeKind::Int:
            // ~はJSのToInt32で既に32bitへ収まるが、-は-INT_MINが2147483648になるため|0で32bitへ戻す
            return op == mir::MirUnaryOp::Neg ? "(" + plain + " | 0)" : plain;
        case TypeKind::UInt:
            // uintは符号なし32bitへ再解釈する（-5は4294967291、~5は4294967290）
            return "(" + plain + " >>> 0)";
        default:
            // 8/16bit整数は代入先スロットのwrapNarrowIntで型幅へ正規化され、浮動小数の符号反転はラップを伴わない
            return plain;
    }
}

cm::hir::TypePtr JSCodeGen::getPlaceType(const mir::MirPlace& place, const mir::MirFunction& func) {
    cm::hir::TypePtr currentType = nullptr;
    if (place.local < func.locals.size()) {
        currentType = func.locals[place.local].type;
    }

    for (const auto& proj : place.projections) {
        if (!currentType)
            return nullptr;

        switch (proj.kind) {
            case mir::ProjectionKind::Field: {
                if (currentType->kind == TypeKind::Struct) {
                    const auto* st = findStructDef(*currentType);
                    if (st && proj.field_id < st->fields.size()) {
                        currentType = st->fields[proj.field_id].type;
                        continue;
                    }
                }
                currentType = nullptr;
                break;
            }
            case mir::ProjectionKind::Index: {
                if (currentType->element_type) {
                    currentType = currentType->element_type;
                } else {
                    currentType = nullptr;
                }
                break;
            }
            case mir::ProjectionKind::Deref: {
                if (currentType->element_type) {
                    currentType = currentType->element_type;
                } else {
                    currentType = nullptr;
                }
                break;
            }
        }
    }
    return currentType;
}

cm::hir::TypePtr JSCodeGen::getOperandType(const mir::MirOperand& operand,
                                           const mir::MirFunction& func) {
    if (operand.kind == mir::MirOperand::Copy || operand.kind == mir::MirOperand::Move) {
        const auto& place = std::get<mir::MirPlace>(operand.data);
        return getPlaceType(place, func);
    }

    // 定数オペランド（true/false/整数リテラル等）の型情報を返す
    if (operand.kind == mir::MirOperand::Constant) {
        const auto& constant = std::get<mir::MirConstant>(operand.data);
        return constant.type;
    }

    return nullptr;
}

std::string JSCodeGen::tagFormatFloatArg(const mir::MirOperand& arg, const mir::MirFunction& func,
                                         const std::string& argStr) {
    // __cm_formatは整数値のdouble（3.0等）を整数と区別して精度・指数指定を適用するため、浮動小数は静的型をタグで渡す。
    // float系のタグは指定子なしの表示をf32精度の最短表現にするためにも使う
    hir::TypePtr t = arg.type;
    if (!t || !t->is_floating()) {
        auto placeType = getOperandType(arg, func);
        if (placeType && placeType->is_floating()) {
            t = placeType;
        }
    }
    if (!t || !t->is_floating()) {
        return argStr;
    }
    const bool isF32 = t->kind == ast::TypeKind::Float || t->kind == ast::TypeKind::UFloat;
    return std::string(isF32 ? "{__f32: " : "{__f64: ") + argStr + "}";
}

}  // namespace cm::codegen::js
