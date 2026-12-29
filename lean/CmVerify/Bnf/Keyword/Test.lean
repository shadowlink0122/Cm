import CmVerify.Bnf.Keyword

/-!
# 予約語の照合の確認

ビルドのときに、小さなソースと文法で、照合の結果を確かめる。
-/

namespace CmVerify.Bnf.Keyword.Test

/-- 確認に使うソース（表の1件が行をまたぐもの、注釈にしたもの、表でないものを含む） -/
def source : String :=
"#include \"lexer.hpp\"

namespace cm {

Token Lexer::next_token() {
    return make({\"x\", 1});
}

// キーワードテーブル初期化
void Lexer::init_keywords() {
    keywords_ = {
        {\"as\", TokenKind::KwAs},     {\"if\", TokenKind::KwIf},
        {\"int\", TokenKind::KwInt},   // {\"old\", TokenKind::KwOld},
        {\"__sizeof__\",
         TokenKind::KwIntrinsicSizeof},
    };
}

void Lexer::add_sv_keywords() {
    keywords_.insert({
        {\"posedge\", TokenKind::KwPosedge},
        {\"bit\", TokenKind::KwBit},
    });
}

}  // namespace cm
"

/-- 読んだ表（読めなければ `none`） -/
def table (text : String) : Option Table := (parse text).toOption

/-- 読めなかった理由（読めれば `none`） -/
def failure (text : String) : Option String :=
  match parse text with
  | .ok _ => none
  | .error es => some ("\n".intercalate es)

/-- `source` の `marker` の行の後ろに `line` を足したソースが、読めずに `word` を含む理由を返すかどうか -/
def rejects (marker line word : String) : Bool :=
  match source.splitOn marker with
  | [before, after] => (failure (before ++ marker ++ line ++ after)).map (Str.hasSub · word) == some true
  | _ => false

/-- `keyword` の規則を `rule` にした文法と、`source` の表を照合した結果の誤り -/
def errors (rule : String) : List String :=
  let checked := checkText [("common/lexical.bnf", s!"@grammar common.lexical\n@skip space ::= ' '+\n{rule}\n")]
  ((table source).map fun t => (compare t checked).texts).getD ["表を読めない"]

/-- 誤りの無い規則 -/
def good : String := "@token keyword ::= 'as' | 'if' | 'int' | '__sizeof__'\n@token identifier ::= [a-z_]+"

-- 表は、関数ごとに分けて読む
#guard table source == some { common := ["as", "if", "int", "__sizeof__"], sv := ["posedge", "bit"] }
-- 知らない関数の中の表と、表が見つからないソースは、読めない
#guard (failure (source ++ "void Lexer::extra() {\n    m = {{\"zz\", TokenKind::KwZz}};\n}\n")).map (Str.hasSub · "extra") == some true
#guard (failure "void Lexer::init_keywords() {\n}\n").isSome
#guard (failure "").isSome
-- 関数の外の表（関数の終わりの後ろと、初めの関数より前）は、読めない
#guard rejects "    });\n}\n" "static const Pair more[] = {{\"zz\", TokenKind::KwZz}};\n" "関数の外"
#guard rejects "namespace cm {\n" "static const Pair first[] = {{\"zz\", TokenKind::KwZz}};\n" "関数の外"
-- 表の変数に、知らない形で語を足すソースは、読めない
#guard rejects "    };\n" "    keywords_[\"zz\"] = TokenKind::KwZz;\n" "知らない形"
#guard rejects "    };\n" "    keywords_.emplace(\"zz\", TokenKind::KwZz);\n" "知らない形"
#guard rejects "    };\n" "    keywords_.try_emplace(\"zz\", TokenKind::KwZz);\n" "知らない形"
#guard rejects "    };\n" "    keywords_.insert(std::make_pair(\"zz\", TokenKind::KwZz));\n" "知らない形"
#guard rejects "    };\n" "    auto& table = keywords_;\n" "知らない形"
-- 表の中の、形の違う件と、`#` で始まる指示は、読めない
#guard rejects "    keywords_ = {\n" "        {\"zz\", cm::TokenKind::KwZz},\n" "読めない件が 1 個"
#guard rejects "    keywords_ = {\n" "        { \"zz\", TokenKind::KwZz },\n" "読めない件が 1 個"
#guard rejects "    keywords_ = {\n" "        {\"zz\", /* 新しい */ TokenKind::KwZz},\n" "ブロックの注釈"
#guard rejects "    keywords_ = {\n" "        /* {\"zz\", TokenKind::KwZz}, */\n" "ブロックの注釈"
#guard rejects "    keywords_ = {\n" "#include \"more.inc\"\n" "`#` で始まる指示"
-- 表を通らずに予約語の字句を作るソースは、読めない
#guard rejects "Token Lexer::next_token() {\n" "    if (text == \"zz\") return Token(TokenKind::KwZz, 0, 0);\n" "表の外（next_token）"
-- 知っている使い方（語を引く、引いた結果を比べる）は、読める
#guard (table (source ++ "Token Lexer::scan() {\n    auto it = keywords_.find(text);\n    if (it != keywords_.end()) {\n    }\n}\n")).isSome

-- 一致すれば、誤りは無い
#guard errors good == []
-- 文法に無い語、実装に無い語、2回書いた語を、それぞれ報告する
#guard errors "@token keyword ::= 'as' | 'if'\n@token identifier ::= [a-z_]+" ==
  ["common/lexical.bnf:3: 実装の予約語が、規則 keyword に無い: int, __sizeof__"]
#guard errors "@token keyword ::= 'as' | 'if' | 'int' | '__sizeof__' | 'trait'\n@token identifier ::= [a-z_]+" ==
  ["common/lexical.bnf:3: 規則 keyword の語が、実装の予約語の表に無い: trait"]
#guard errors "@token keyword ::= 'as' | 'if' | 'int' | '__sizeof__' | 'if'\n@token identifier ::= [a-z_]+" ==
  ["common/lexical.bnf:3: 規則 keyword に、同じ語が2回ある: if"]
-- 識別子の規則より後ろに書くと、予約語の字句にならない
#guard errors "@token identifier ::= [a-z_]+\n@token keyword ::= 'as' | 'if' | 'int' | '__sizeof__'" ==
  ["common/lexical.bnf:4: 予約語 4 個が、keyword の字句にならない（keyword を、同じ語に一致する規則より前に書く）: as, if, int, __sizeof__"]
-- リテラルを並べた形でない規則と、`@token` でない規則は、照合できない
#guard errors "@token keyword ::= 'as' | 'i' 'f'\n@token identifier ::= [a-z_]+" ==
  ["common/lexical.bnf:3: 規則 keyword は、`@token` で、リテラルを `|` で並べた形にする"]
#guard errors "@token identifier ::= [a-z_]+ | keyword\n@fragment keyword ::= 'as'" ==
  ["common/lexical.bnf:4: 規則 keyword は、`@token` で、リテラルを `|` で並べた形にする"]
-- 文法のディレクトリを渡すと、ファイルの前に付く
#guard ((table source).map fun t =>
    (compare t (checkText [("common/lexical.bnf", "@grammar common.lexical\n@token keyword ::= 'as' | 'if' | 'int'\n")])).texts "docs/bnf/") ==
  some ["docs/bnf/common/lexical.bnf:2: 実装の予約語が、規則 keyword に無い: __sizeof__"]
-- 規則が無い
#guard errors "@token identifier ::= [a-z_]+" == ["文法 common.lexical に、規則 keyword が無い（文法の誤りを直してから照合する）"]

end CmVerify.Bnf.Keyword.Test
