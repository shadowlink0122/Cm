#include "codegen.hpp"

#include "internal/codegen/js/emit/builtins.hpp"
#include "internal/codegen/js/emit/runtime.hpp"
#include "types.hpp"

#include <algorithm>
#include <fstream>
#include <functional>
#include <iomanip>
#include <iostream>
#include <map>
#include <optional>
#include <set>
#include <stdexcept>
#include <string>

namespace cm::codegen::js {

using ast::TypeKind;

JSCodeGen::JSCodeGen(const JSCodeGenOptions& options)
    : options_(options), emitter_(options.indentSpaces) {}

// グローバル変数の一意なJS識別子（L1: sanitizeIdentifierの多対一縮退による衝突を宣言順の連番で防ぐ）
std::string JSCodeGen::globalVarName(const std::string& name) {
    auto [it, inserted] = global_name_ids_.emplace(name, global_name_ids_.size());
    return "__global_" + sanitizeIdentifier(name) + "_g" + std::to_string(it->second);
}

void JSCodeGen::compile(const mir::MirProgram& program) {
    // 出力クリア
    emitter_.clear();
    generated_functions_.clear();
    static_vars_.clear();
    function_map_.clear();
    used_runtime_helpers_.clear();

    // ポインタ使用バリデーション（malloc/free/void*検出）
    if (!validatePointerUsage(program)) {
        throw std::runtime_error("JSターゲットで禁止されたポインタ操作が検出されました");
    }

    // 構造体マップ構築
    for (const auto& st : program.structs) {
        if (st) {
            struct_map_[st->name] = st.get();
        }
    }

    // typedefマップ（ユニオンtypedef名→実体の解決用。変種が引けない名前のままではタグ計算が失敗する）
    typedef_map_ = program.typedef_defs;

    enum_defs_ = &program.enums;

    // インターフェース名を収集
    for (const auto& iface : program.interfaces) {
        if (iface) {
            interface_names_.insert(iface->name);
        }
    }

    // 関数マップ構築（クロージャキャプチャ用）
    for (const auto& func : program.functions) {
        if (func) {
            function_map_[func->name] = func.get();
        }
    }

    // static変数を収集
    collectStaticVars(program);

    // プリアンブル
    emitPreamble();

    // インポート文生成（use "pkg" { ... } / extern関数のpackage_name）
    emitImports(program);

    // static変数をグローバルスコープで宣言
    emitStaticVars();

    // グローバル変数をモジュールレベルで宣言（関数間で共有）
    emitGlobalVars(program);

    // TypeScript出力: struct interface宣言（コンストラクタ関数より前に出力し、以降の型注釈から参照できるようにする）
    if (options_.emitTypeScript) {
        for (const auto& st : program.structs) {
            if (st) {
                emitStructInterface(*st);
            }
        }
    }

    // 構造体コンストラクタ
    for (const auto& st : program.structs) {
        if (st) {
            emitStruct(*st);
        }
    }

    // vtable（インターフェースディスパッチ用）
    emitVTables(program);

    // 関数
    for (const auto& func : program.functions) {
        if (func && !func->is_extern) {
            emitFunction(*func, program);
        }
    }

    // 生成コードから必要なランタイムヘルパーを抽出
    used_runtime_helpers_ = collectUsedRuntimeHelpers(emitter_.getCode());
    bool needs_web_runtime = emitter_.getCode().find("cm.web.") != std::string::npos;
    // 構造体コピーの型駆動ヘルパー: 本文が参照する__cm_copy_*を閉包生成し、ヘルパー本体が呼ぶランタイム（フォールバックの__cm_clone・インターフェース値の__cm_iface_copy）を依存に含める
    const std::string struct_copy_helpers = buildStructCopyHelpers();
    for (const char* runtime_helper : {"__cm_clone", "__cm_iface_copy"}) {
        if (struct_copy_helpers.find(std::string(runtime_helper) + "(") != std::string::npos) {
            used_runtime_helpers_.insert(runtime_helper);
        }
    }
    expandRuntimeHelperDependencies(used_runtime_helpers_);
    emitRuntime(emitter_, used_runtime_helpers_);
    if (!struct_copy_helpers.empty()) {
        std::istringstream helper_lines(struct_copy_helpers);
        for (std::string line; std::getline(helper_lines, line);) {
            emitter_.emitLine(line);
        }
        emitter_.emitLine();
    }
    if (needs_web_runtime) {
        emitWebRuntime(emitter_);
    }

    // ポストアンブル（main呼び出し等）
    emitPostamble(program);

    // ファイル出力
    if (!options_.outputFile.empty()) {
        std::ofstream file(options_.outputFile);
        if (!file.is_open()) {
            throw std::runtime_error("Cannot open output file: " + options_.outputFile);
        }
        file << emitter_.getCode();
        file.close();

        if (options_.verbose) {
            std::cout << "Generated: " << options_.outputFile << std::endl;
        }
    }

    // HTMLラッパー生成
    if (options_.generateHTML) {
        std::string htmlFile = options_.outputFile;
        size_t pos = htmlFile.rfind('.');
        if (pos != std::string::npos) {
            htmlFile = htmlFile.substr(0, pos) + ".html";
        } else {
            htmlFile += ".html";
        }

        std::string scriptSrc = options_.outputFile.empty() ? "output.js" : options_.outputFile;
        size_t slash = scriptSrc.find_last_of("/\\");
        if (slash != std::string::npos) {
            scriptSrc = scriptSrc.substr(slash + 1);
        }

        std::ofstream html(htmlFile);
        if (html.is_open()) {
            html << "<!DOCTYPE html>\n";
            html << "<html lang=\"ja\">\n<head>\n";
            html << "    <meta charset=\"UTF-8\">\n";
            html << "    <meta name=\"viewport\" content=\"width=device-width, "
                    "initial-scale=1.0\">\n";
            html << "    <title>Cm Application</title>\n";
            html << "    <style id=\"cm-style\">\n";
            html << "        *, *::before, *::after { box-sizing: border-box; "
                    "margin: 0; padding: 0; }\n";
            html << "        body { font-family: system-ui, -apple-system, sans-serif; }\n";
            html << "    </style>\n";
            html << "</head>\n<body>\n";
            html << "    <div id=\"cm-root\"></div>\n";
            html << "    <script src=\"" << scriptSrc << "\"></script>\n";
            html << "</body>\n</html>\n";
            html.close();

            if (options_.verbose) {
                std::cout << "Generated: " << htmlFile << std::endl;
            }
        }
    }
}

void JSCodeGen::emitPreamble() {
    if (options_.useStrictMode) {
        emitter_.emitLine("\"use strict\";");
        emitter_.emitLine();
    }
    // TypeScript出力: @types/nodeへ依存せず型検査を通すため、ランタイムが使うNodeグローバルをambient宣言する
    // （require/process/module は生成コードとランタイムヘルパーが参照する。tscのlibはes2017以降を想定）
    if (options_.emitTypeScript) {
        emitter_.emitLine("declare function require(name: string): any;");
        emitter_.emitLine("declare const process: any;");
        emitter_.emitLine("declare const module: any;");
        emitter_.emitLine("declare const console: any;");
        emitter_.emitLine();
    }
}

void JSCodeGen::emitImports(const mir::MirProgram& program) {
    // パッケージ名を収集（重複排除）
    // key: パッケージ名, value: エイリアス（空の場合はパッケージ名ベース）
    std::map<std::string, std::string> packages;

    // 1. MIR importsからパッケージを収集
    for (const auto& imp : program.imports) {
        if (!imp || imp->package_name.empty())
            continue;
        std::string alias = imp->alias;
        if (alias.empty()) {
            // パッケージ名からエイリアスを生成
            // "@scope/pkg" -> "pkg", "lodash" -> "lodash"
            alias = imp->package_name;
            size_t slashPos = alias.rfind('/');
            if (slashPos != std::string::npos) {
                alias = alias.substr(slashPos + 1);
            }
            // ハイフンをアンダースコアに変換（JS識別子として有効に）
            for (auto& c : alias) {
                if (c == '-')
                    c = '_';
            }
        }
        packages[imp->package_name] = alias;
    }

    // 2. extern関数のpackage_nameからパッケージを収集
    for (const auto& func : program.functions) {
        if (!func || !func->is_extern)
            continue;
        if (func->package_name.empty())
            continue;
        // "js"と"libc"は組み込みなのでスキップ
        if (func->package_name == "js" || func->package_name == "libc")
            continue;
        if (packages.count(func->package_name) == 0) {
            std::string alias = func->package_name;
            size_t slashPos = alias.rfind('/');
            if (slashPos != std::string::npos) {
                alias = alias.substr(slashPos + 1);
            }
            for (auto& c : alias) {
                if (c == '-')
                    c = '_';
            }
            packages[func->package_name] = alias;
        }
    }

    // 3. import/require文を出力
    if (!packages.empty()) {
        for (const auto& [pkg, alias] : packages) {
            if (options_.esModule) {
                // ESModule形式: import alias from "pkg";
                emitter_.emitLine("import " + alias + " from \"" + pkg + "\";");
            } else {
                // CommonJS形式: const alias = require("pkg");
                emitter_.emitLine("const " + alias + " = require(\"" + pkg + "\");");
            }
        }
        emitter_.emitLine();
    }
}

void JSCodeGen::emitPostamble(const mir::MirProgram& program) {
    emitter_.emitLine();

    // main関数を探して呼び出し
    bool hasMain = false;
    for (const auto& func : program.functions) {
        if (func && func->name == "main") {
            hasMain = true;
            break;
        }
    }

    if (hasMain) {
        emitter_.emitLine("// Entry point");
        if (options_.esModule) {
            emitter_.emitLine("export { main };");
        }

        // async mainの場合はIIAFE（即時実行async関数式）でラップ
        bool isAsyncMain = false;
        for (const auto& func : program.functions) {
            if (func && func->name == "main" && func->is_async) {
                isAsyncMain = true;
                break;
            }
        }

        if (isAsyncMain) {
            // async mainはawaitで呼び出し、IIAFEで包む
            emitter_.emitLine(
                "(async () => { "
                "const __exit_code = await main(); "
                "if (__exit_code && typeof process !== 'undefined') process.exit(__exit_code); "
                "})();");
        } else {
            // 通常のmainは同期呼び出し
            emitter_.emitLine(
                "const __exit_code = main(); "
                "if (__exit_code && typeof process !== 'undefined') process.exit(__exit_code);");
        }
    }
}

void JSCodeGen::emitVTables(const mir::MirProgram& program) {
    if (program.vtables.empty()) {
        return;
    }

    emitter_.emitLine("// VTables for interface dispatch");

    for (const auto& vtable : program.vtables) {
        if (!vtable)
            continue;

        // すべてのメソッド実装が存在するか確認（ジェネリックテンプレートの除外）
        bool allMethodsExist = true;
        for (const auto& entry : vtable->entries) {
            if (function_map_.find(entry.impl_function_name) == function_map_.end()) {
                allMethodsExist = false;
                break;
            }
        }
        if (!allMethodsExist) {
            continue;
        }

        std::string vtableName = sanitizeIdentifier(vtable->type_name) + "_" +
                                 sanitizeIdentifier(vtable->interface_name) + "_vtable";

        emitter_.emitLine("const " + vtableName + " = {");
        emitter_.increaseIndent();

        for (const auto& entry : vtable->entries) {
            emitter_.emitLine(sanitizeIdentifier(entry.method_name) + ": " +
                              sanitizeIdentifier(entry.impl_function_name) + ",");
        }
        // 末尾は破棄スロット: インターフェース値が所有するboxを破棄するときに呼ぶ具象型のdtor（無ければ何もしない）
        const std::string dtorName = vtable->type_name + "__dtor";
        std::string dropImpl = options_.emitTypeScript ? "(_self: unknown) => {}" : "(_self) => {}";
        if (function_map_.count(dtorName) > 0) {
            dropImpl = sanitizeIdentifier(dtorName);
        }
        emitter_.emitLine(sanitizeIdentifier(mir::kInterfaceBoxDropMethod) + ": " + dropImpl);

        emitter_.decreaseIndent();
        emitter_.emitLine("};");
    }
    emitter_.emitLine();
}

void JSCodeGen::emitStruct(const mir::MirStruct& st) {
    // デフォルト構造体コンストラクタは出力しない
    (void)st;
    return;
}

void JSCodeGen::collectStaticVars(const mir::MirProgram& program) {
    for (const auto& func : program.functions) {
        if (!func || func->is_extern)
            continue;

        for (const auto& local : func->locals) {
            if (local.is_static) {
                std::string globalName = "__static_" + sanitizeIdentifier(func->name) + "_" +
                                         sanitizeIdentifier(local.name);
                std::string defaultVal = local.type ? jsDefaultValue(*local.type) : "null";
                static_vars_[globalName] = defaultVal;
            }
        }
    }
}

void JSCodeGen::emitStaticVars() {
    if (static_vars_.empty())
        return;

    emitter_.emitLine("// Static variables");
    for (const auto& [name, defaultVal] : static_vars_) {
        emitter_.emitLine("let " + name + " = " + defaultVal + ";");
    }
    emitter_.emitLine();
}

void JSCodeGen::emitGlobalVars(const mir::MirProgram& program) {
    bool emitted_any = false;
    for (const auto& gv : program.global_vars) {
        // SVの連続代入（assign文）はJSでは対象外
        if (!gv || gv->is_assign)
            continue;

        std::string initVal;
        if (gv->init_value) {
            initVal = emitConstant(*gv->init_value);
        } else if (gv->type) {
            if (gv->type->kind == ast::TypeKind::Struct &&
                interface_names_.count(gv->type->name) == 0 &&
                struct_map_.count(gv->type->name) > 0) {
                initVal = getStructDefaultValue(*gv->type);
            } else {
                initVal = jsDefaultValue(*gv->type);
            }
        } else {
            initVal = "null";
        }

        if (!emitted_any) {
            emitter_.emitLine("// Global variables");
            emitted_any = true;
        }
        emitter_.emitLine("let " + globalVarName(gv->name) + " = " + initVal + ";");
    }
    if (emitted_any) {
        emitter_.emitLine();
    }
}

}  // namespace cm::codegen::js
