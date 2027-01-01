#!/usr/bin/env bash
# GATE-09: 既にある命題（lean/Challenge/）を変えたか消した変更に、人の確認を求める警告を出す
#
# 使い方: scripts/lean/gate/changed.sh <比べる元のコミット> [比べる先のコミット（既定は HEAD）]
#
# - 命題ごとに、注釈を除いた文面を比べる（行を足すだけで前提を足す変更も、命題の変更として見つける）
# - 命題に効く行（その命題が入っている namespace と section、そこまでに書いた import、open、variable）も、命題ごとに比べる
# - 決めた形でない行（命題のファイルに書けない行）と、文字列や注釈の範囲を文面から決められない書き方にも、警告を出す
# - NULを含むファイルにも、警告を出す（awkによって、行の読み方が変わる。macOSのawkは、行をNULで打ち切る）
# - 命題を足すだけの変更、注釈だけの変更、空白の数だけの変更では、警告を出さない（空白を足したり無くしたりする整形と、文字列の中の空白の変更には、出す）
# - 警告を出しても、終了コードは0である（命題を変えてよいかどうかは、人が決める）。比べるコミットが無いなど、調べられないときは2で終わる
# - 調べるリポジトリは、GATE_REPO で変えられる（確認用。既定はこのリポジトリ）
set -euo pipefail

if [ $# -lt 1 ] || [ $# -gt 2 ]; then
    echo "使い方: $0 <比べる元のコミット> [比べる先のコミット]" >&2
    exit 2
fi
base="$1"
head="${2:-HEAD}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
repo="${GATE_REPO:-$root}"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# 比べるコミットが無いときに、何も調べずに合格にしない（取得の深さが足りないと、比べる元が無い）
for rev in "$base" "$head"; do
    if ! git -C "$repo" rev-parse --verify --quiet "${rev}^{commit}" > /dev/null 2>&1; then
        echo "❌ 比べるコミットが無い: ${rev}" >&2
        exit 2
    fi
done

# 命令を始める単語の一覧は、Leanの側の定義（commandWords）から読む（同じ一覧を2か所に書かない）
words="$(awk '/^def commandWords/ { on = 1; next } on { print } on && /\]/ { exit }' "$root/lean/CmVerify/Meta.lean" | grep -o '"[^"]*"' | tr -d '"' | tr '\n' ' ')"
if [ "$(wc -w <<< "$words")" -lt 100 ]; then
    echo "❌ 命令を始める単語の一覧（lean/CmVerify/Meta.lean の commandWords）を読めない" >&2
    exit 2
fi

# normalize: Leanのソースを読み、注釈を除いて、次の行を出す
# - S、名前、効く行、決めた形でない行、文面: 命題（名前には、外側の namespace を付ける。別の名前空間へ移した命題を、同じ命題として扱わない）
# - L、名前、行の番号: 命題の始まる行（比べるときには使わず、注釈を付ける位置に使う）
# - G、決めた形でない行: ファイルの全体の、決めた形でない行
# - X、行の番号、説明: 文字列や注釈の範囲を、文面から決められない書き方
# 読み方は、次のとおり
# - 文字列、生の文字列（r"…"、r#"…"#）、«…» の中の `--` と `/-` は、注釈にしない
# - `\r\n` は、Leanと同じように、読む前に `\n` に直す（コードの中に残った `\r` は、決められない書き方にする）
# - 文字列の中の空白は、そのまま比べる（\001 から \004 に置き換えておき、表示するときに戻す）
# - 命題は、字下げしていない行の `theorem` から、`:= sorry` で終わる行まで（閉じた後の字下げした行は、決めた形でない行にする）
# - 命題の中に、命令を始める単語か `@[` があれば、その命題も、決めた形でない行にする（途中から別の命令が始まり、後ろの命題に効きうる）
# - 効く行は、開いている namespace と section の行と、その中でそこまでに書いた import、open、variable の行
# - 決めた形でない行は、どこに書いても、後ろの全ての命題に効くものとして扱う
normalize() {
    LC_ALL=C awk -v words="$words" '
        function keep(ch) { return ch == " " ? "\001" : (ch == "\t" ? "\002" : (ch == "\n" ? "\003" : (ch == "\r" ? "\004" : ch))) }
        function ident(ch) { return (ch in isid) }
        function high(ch) { return (ch in ishigh) }
        function flag(why) { print "X\t" row "\t" why }
        # ends(s, w): s が w で終わるか
        function ends(s, w) { return length(s) >= length(w) && substr(s, length(s) - length(w) + 1) == w }
        # rep(n): 文字列の中身などを隠す印を、n 個並べる
        function rep(n,   out) { out = ""; while (n-- > 0) out = out "\001"; return out }
        # wordend(w, pre): 識別子の文字と `.` の並び w を、Leanの字句の規則で単語に分けたときの、終わりの読み方（pre は、並びの前の文面）
        # - "I:名前" は識別子（字句の表にあれば、予約語になる）、"N" は予約語にならない識別子（名前のリテラルと `«…»` の続き）
        # - "S" は、並びが無いか、記号（`.` の並び、単語の始まりの `!` と `?`）で終わる
        # - "U" は、文面から決められない（数のリテラル、`#check` の `#` の直後、記号か文字かを決められない文字の直後など）
        function wordend(w, pre,   b1, b2, state, k, ch, acc, fixed, first, n) {
            if (w == "") return "S"
            b1 = substr(pre, length(pre), 1); b2 = substr(pre, length(pre) - 1, 1)
            state = "start"
            if (substr(w, 1, 1) == "\047" && (b1 == "]" || b1 == "#" || high(b1))) {
                # `]\047` の `\047` は、前の単語の一部である（`#\047` と `+1]\047` は、名前空間を開くかどうかで読み方が変わる）
                if (b1 != "]" || pre ~ /[+]1\]$/) return "U"
                w = substr(w, 2)
                if (w == "") return "S"
            } else {
                if (high(b1) || b1 == "#" || b1 == "~" || (b1 == "(" && b2 == "`")) return "U"
                if (b1 == "\006") state = "closed"
                else if (b1 == "`") state = "tick"
            }
            acc = ""; fixed = 0; n = length(w)
            for (k = 1; k <= n; k++) {
                ch = substr(w, k, 1)
                first = (ch ~ /^[A-Za-z_]$/)
                if (state == "ident") { if (ch == ".") state = "dot"; else acc = acc ch; continue }
                if (state == "dot") {
                    if (first) { acc = acc "." ch; state = "ident"; continue }
                } else if (state == "closed") {
                    if (ch == ".") { state = "dot"; acc = ""; fixed = 1; continue }
                    if (first) { acc = ch; fixed = 0; state = "ident"; continue }
                } else if (first) { acc = ch; fixed = (state == "tick"); state = "ident"; continue }
                # 識別子が続かないところ（`.`、`!`、`?` は記号で、ほかは決められない）
                if (ch == "." || ch == "!" || ch == "?") { state = "start"; continue }
                return "U"
            }
            if (state == "ident") return fixed ? "N" : ("I:" acc)
            return "S"
        }
        # islast(kind, w): 並びの最後の単語が w か（決められないときは、w で終わっていれば、そうだとして扱う）
        function islast(kind, w) { return (kind == "I:" w) || (kind == "U" && ends(word, w)) }
        # finish(next): コードの中の単語が終わったときに、読み分けられない構文の単語かどうかを調べる
        function finish(nextch,   w, kind, hit) {
            if (word == "") return
            kind = wordend(word, substr(mask, 1, length(mask) - length(word)))
            hit = ""
            for (w in interp) if (islast(kind, w)) hit = w
            if (hit != "") flag("`" hit "` は、文字列の埋め込みを読むので、中の文字列を読み分けられない")
            if (nextch == "[" && (ends(word, "trace") || ends(word, "trace_goal"))) flag("`" word "[…]` は、文字列の埋め込みを読むので、中の文字列を読み分けられない")
            if (nextch == "%" && ends(word, "html")) flag("`html%` は、生の文面を読むので、読み分けられない")
            if (islast(kind, "include_str")) flag("`include_str` は、ファイルの中身を取り込むので、命題が文面に現れない")
            word = ""
        }
        # cmdin(tok, pre): 識別子の文字と `.` の並び tok に、単語として現れる、命令を始める単語（pre は、並びの前の文面）
        function cmdin(tok, pre,   b1, w, n, k, ch, state, acc, at, after) {
            b1 = substr(pre, length(pre), 1)
            # `#check` のように `#` で始まる単語は、後ろに何が続いても、単語になる（Leanは、`#checkx` を `#check` と `x` に分けて読む）
            if (b1 == "#") { for (w in cmd) if (substr(w, 1, 1) == "#" && index("#" tok, w) == 1) return w }
            if (wordend(tok, pre) != "U") {
                # 単語に分けて、識別子ごとに調べる（`x.open` は1つの識別子で、`!open` と `x..open` の `open` は単語である）
                state = "start"; acc = ""; n = length(tok)
                # `«…»` の直後の `.` は、識別子を続ける（続いた識別子は、命令を始める単語にならない）
                if (b1 == "\006" && substr(tok, 1, 1) == ".") { state = "ident"; acc = "\006" }
                for (k = 1; k <= n + 1; k++) {
                    ch = (k <= n) ? substr(tok, k, 1) : " "
                    if (state == "ident") {
                        if (ch == ".") { state = "dot"; continue }
                        if (k <= n) { acc = acc ch; continue }
                    }
                    if (state == "dot" && ch ~ /^[A-Za-z_]$/) { acc = acc "." ch; state = "ident"; continue }
                    if (acc != "" && (acc in cmd)) return acc
                    acc = ""
                    if (ch ~ /^[A-Za-z_]$/) { acc = ch; state = "ident" } else state = "start"
                }
                return ""
            }
            # 決められないとき（数のリテラルの直後など）は、単語の終わりで切れる形で含んでいれば、単語として扱う
            for (w in cmd) {
                if (substr(w, 1, 1) == "#") continue
                at = index(tok, w)
                while (at > 0) {
                    after = substr(tok, at + length(w), 1)
                    if (after == "" || !ident(after)) return w
                    k = index(substr(tok, at + 1), w)
                    at = (k > 0) ? at + k : 0
                }
            }
            return ""
        }
        # hidden(m): 命題の文面（文字列の中身を除いたもの）にある、命令を始める単語
        function hidden(m,   k, ch, tok, len, w) {
            len = length(m); tok = ""
            for (k = 1; k <= len + 1; k++) {
                ch = (k <= len) ? substr(m, k, 1) : " "
                if (ident(ch) || ch == ".") { tok = tok ch; continue }
                if (tok != "") {
                    w = cmdin(tok, substr(m, 1, k - 1 - length(tok)))
                    if (w != "") return w
                    tok = ""
                }
                if (ch == "@" && substr(m, k + 1, 1) == "[") return "@["
            }
            return ""
        }
        # litsize(at): at 文字目の `\047` から始まる、文字のリテラルの長さ（その形でなければ0。中身が改行なら-1）
        function litsize(at,   e1, e2, n) {
            e1 = substr(text, at + 1, 1); e2 = substr(text, at + 2, 1)
            if (e1 == "" || e1 == "\047") return 0
            if (e1 == "\\") {
                if (e2 == "x" && substr(text, at + 5, 1) == "\047") return 6
                if (e2 == "u" && substr(text, at + 7, 1) == "\047") return 8
                return (e2 != "" && substr(text, at + 3, 1) == "\047") ? 4 : 0
            }
            # 中身の1文字の、バイトの数
            n = (e1 < "\300") ? 1 : ((e1 < "\340") ? 2 : ((e1 < "\360") ? 3 : 4))
            if (substr(text, at + 1 + n, 1) != "\047") return 0
            return (e1 == "\n") ? -1 : n + 2
        }
        # prime(size): コードの中の `\047` の読み方（"J" は前の単語の続き、"L" は文字のリテラルの始まり、"F" は決められない）
        function prime(size,   pre, b1, kind) {
            pre = substr(mask, 1, length(mask) - length(word)); b1 = substr(pre, length(pre), 1)
            if (word != "") {
                kind = wordend(word, pre)
                if (kind == "S") return "L"
                if (kind != "U") return "J"
                if (!high(b1)) return "F"
                # 記号か文字かを決められない文字の後ろ（`σx\047` は、どちらでも識別子の続きである）
                kind = wordend(word, " ")
                if (kind == "S") return "L"
                if (kind != "U") return "J"
                return (size != 0) ? "F" : "J"
            }
            if (b1 == "]") return (pre ~ /[+]1\]$/) ? "F" : "J"
            if (b1 == "#") return "F"
            if (high(b1)) return (size != 0) ? "F" : "J"
            return "L"
        }
        function put() {
            if (key == "") return
            print "S\t" key "\t:" context() "\t:" other "\t" chunk
            if (hidden(mchunk) != "") other = other "\005" chunk
            key = ""; chunk = ""; mchunk = ""
        }
        function scope(   k, out) {
            out = ""
            for (k = 1; k <= depth; k++) if (name[k] != "") out = out name[k] "."
            return out
        }
        function context(   k, out) {
            out = ""
            for (k = 0; k <= depth; k++) out = out (head[k] == "" ? "" : "\005" head[k]) body[k]
            return out
        }
        BEGIN {
            nw = split(words, list, " ")
            for (k = 1; k <= nw; k++) cmd[list[k]] = 1
            nw = split("s! f! m! println! dbg_trace throwError throwErrorAt throwNamedError throwNamedErrorAt logNamedError logNamedErrorAt logNamedWarning logNamedWarningAt reportIssue! reportDbgIssue! reportEMatchIssue!", list, " ")
            for (k = 1; k <= nw; k++) interp[list[k]] = 1
            chars = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_!?\047"
            for (k = 1; k <= length(chars); k++) isid[substr(chars, k, 1)] = 1
            for (k = 128; k < 256; k++) ishigh[sprintf("%c", k)] = 1
            # 置き換えに使う制御文字が、元の文面にあれば、別の2文字に置き換える
            for (k = 1; k <= 7; k++) esc[sprintf("%c", k)] = "\007" k
        }
        # Leanは、読む前に `\r\n` を `\n` に直す（直すのは1回だけなので、行の終わりの `\r` を1つだけ除く）
        { sub(/\r$/, ""); text = text $0 "\n" }
        END {
            n = length(text); count = 0; line = ""; mask = ""; word = ""
            nested = 0; instr = 0; escaped = 0; inraw = 0; quoted = 0; inline = 0; i = 1; row = 1; first = 1
            lead = substr(text, 1, 1)
            while (i <= n) {
                c = substr(text, i, 1); d = substr(text, i + 1, 1)
                if (c == "\n" && !instr && !inraw && !quoted) {
                    finish(c)
                    lines[++count] = line; masks[count] = mask; rows[count] = first; leads[count] = lead
                    row++; first = row; line = ""; mask = ""; inline = 0; lead = d; i++; continue
                }
                if (c == "\n") row++
                if (c in esc) c = esc[c]
                if (inline) { i++; continue }
                if (nested > 0) {
                    if (c == "-" && d == "/") {
                        # 注釈は、空白と同じに読む（`x/- -/y` は、`xy` ではない）
                        if (--nested == 0 && substr(mask, length(mask), 1) != " ") { line = line " "; mask = mask " " }
                        i += 2; continue
                    }
                    if (c == "/" && d == "-") { nested++; i += 2; continue }
                    i++; continue
                }
                if (instr) {
                    if (escaped) { escaped = 0; line = line keep(c); mask = mask "\001"; i++; continue }
                    if (c == "\\") { escaped = 1; line = line c; mask = mask "\001"; i++; continue }
                    if (c == "\"") { instr = 0; line = line c; mask = mask c; i++; continue }
                    line = line keep(c); mask = mask "\001"; i++; continue
                }
                if (inraw) {
                    if (c == "\"" && substr(text, i + 1, hashes) == marks) { inraw = 0; line = line c marks; mask = mask c rep(hashes); i += 1 + hashes; continue }
                    line = line keep(c); mask = mask "\001"; i++; continue
                }
                if (quoted) {
                    # `«…»` は、行をまたいで続く（終わりの印は、後ろの単語の読み方に使う）
                    if (c == "\302" && d == "\273") { quoted = 0; line = line c d; mask = mask "\001\006"; i += 2; continue }
                    line = line keep(c); mask = mask "\001"; i++; continue
                }
                prev = substr(mask, length(mask), 1)
                if (c == "r") {
                    hashes = 0
                    while (substr(text, i + 1 + hashes, 1) == "#") hashes++
                    if (substr(text, i + 1 + hashes, 1) == "\"") {
                        # 単語の始まりの `r` だけが、生の文字列を始める（識別子の続きの `r` の後ろは、ふつうの文字列である）
                        kind = wordend(word "r", substr(mask, 1, length(mask) - length(word)))
                        if (kind == "I:r" || kind == "U") {
                            if (kind == "U") flag((word ~ /(^|[.])[0-9][0-9A-Za-z_!?\047]*$/) ? "数の直後に生の文字列がある" : "`r` の直後に文字列があり、生の文字列の始まりかどうかを決められない")
                            # `.` の直後の名前を、Leanは識別子として読む（`(x).r` の後ろの文字列は、生の文字列ではない）
                            if (kind == "I:r" && substr(word, length(word), 1) == ".") flag("`.` の直後の `r` の後ろに文字列があり、生の文字列かどうかを決められない")
                            finish(c)
                            marks = substr(text, i + 1, hashes); inraw = 1
                            line = line c marks "\""; mask = mask rep(1 + hashes) "\""; i += 2 + hashes; continue
                        }
                    }
                }
                if (c == "\047") {
                    size = litsize(i)
                    how = prime(size)
                    if (how == "F") flag("`\047` が、文字のリテラルの始まりか、前の単語の続きかを決められない")
                    if (how != "J" && size < 0) { flag("文字のリテラルの中に改行がある"); size = 0 }
                    if (how != "J" && size > 0) {
                        # 文字のリテラル（中の空白は、そのまま比べる）
                        finish(c)
                        line = line c
                        for (q = 1; q <= size - 2; q++) { e1 = substr(text, i + q, 1); line = line ((e1 in esc) ? esc[e1] : keep(e1)) }
                        line = line "\047"; mask = mask rep(size); i += size; continue
                    }
                }
                if (ident(c) || c == ".") { word = word c; line = line c; mask = mask c; i++; continue }
                finish(c)
                if (c == "\r") flag("改行の一部でない `\\r` がある（Leanは、字句の誤りにする）")
                if (c == "\302" && d == "\253") { quoted = 1; line = line c d; mask = mask "\001\001"; i += 2; continue }
                if (c == "-" && d == "-") {
                    if (prev != "<") { inline = 1; i += 2; continue }
                    flag("`<--` は、注釈の始まりかどうかを決められない")
                }
                if (c == "/" && d == "-") {
                    # Leanは、注釈を始める印の次の1文字を、注釈の終わりや入れ子の始まりの一部として読まない（`/-/-/` は、閉じた注釈である）
                    if (prev != "/" && prev != "\\") { nested = 1; i += (substr(text, i + 2, 1) == "\n") ? 2 : 3; continue }
                    flag("`" prev "/-` は、注釈の始まりかどうかを決められない")
                }
                if (c == "`" && d == "(") flag("構文の引用は、生の文面を読むことがあるので、読み分けられない")
                if (c == "\"") instr = 1
                line = line c; mask = mask c; i++
            }
            finish("\n")
            lines[++count] = line; masks[count] = mask; rows[count] = first; leads[count] = lead
            depth = 0; key = ""; chunk = ""; mchunk = ""; other = ""; open = 0
            head[0] = ""; body[0] = ""
            for (j = 1; j <= count; j++) {
                indented = (leads[j] == " " || leads[j] == "\t")
                t = lines[j]; gsub(/[ \t\r\n]+/, " ", t); sub(/^ /, "", t); sub(/ $/, "", t)
                m = masks[j]; gsub(/[ \t\r\n]+/, " ", m); sub(/^ /, "", m); sub(/ $/, "", m)
                if (t == "") continue
                if (indented) {
                    if (key != "" && open) { chunk = chunk " " t; mchunk = mchunk " " m; open = (t !~ /:= sorry$/) }
                    else { put(); other = other "\005" t }
                    continue
                }
                put()
                nm = split(m, mw, " "); split(t, tw, " ")
                if (mw[1] == "theorem") {
                    key = scope() (tw[2] == "" ? "?" : tw[2]); chunk = t; mchunk = substr(m, 8); open = (t !~ /:= sorry$/)
                    print "L\t" key "\t" rows[j]
                }
                else if (mw[1] == "namespace" && nm == 2) { depth++; name[depth] = tw[2]; head[depth] = t; body[depth] = "" }
                else if (mw[1] == "section" && nm <= 2) { depth++; name[depth] = ""; head[depth] = t; body[depth] = "" }
                else if (mw[1] == "end" && nm <= 2 && depth > 0) depth--
                else if ((mw[1] == "import" || mw[1] == "open" || mw[1] == "variable") && hidden(substr(m, length(mw[1]) + 1)) == "") body[depth] = body[depth] "\005" t
                else other = other "\005" t
            }
            put()
            print "G\t:" other
        }
    '
}

# plain <文面>: 命題の文面や、命題に効く行を、読める形に戻す（先頭の印を除き、区切りと、文字列の中の空白を戻す）
plain() {
    local text="${1#:}"
    text="${text#$'\005'}"
    [ -n "$text" ] || text="（無し）"
    printf '%s\n' "$text" | LC_ALL=C sed -e $'s/\005/ ; /g' | LC_ALL=C tr '\001\002\003\004' '    '
}

# show <説明> <文面> [決めた形でない行]: 1行で出す
show() {
    local rest="${3:-:}"
    if [ "$rest" = ":" ]; then
        printf '  %s: %s\n' "$1" "$(plain "$2")" | cut -c1-300
    else
        printf '  %s: %s ／ 決めた形でない行: %s\n' "$1" "$(plain "$2")" "$(plain "$rest")" | cut -c1-300
    fi
}

# note <ファイル> <行の番号> <説明>: GitHubで注釈を付ける位置を書き留める
note() {
    printf '%s\t%s\t%s\n' "$1" "$2" "$3" >> "$work/notes.txt"
}

# field <名前> <列の番号>: 比べる先の命題の、列の値
field() {
    awk -F '\t' -v name="$1" -v col="$2" '$2 == name { print $col; exit }' "$work/new.s"
}

# reasons <ファイル>: 既にある命題が変わっていれば、その説明を出す（変わっていなければ、何も出さない）
reasons() {
    local file="$1"
    if ! git -C "$repo" cat-file -e "$base:$file" 2> /dev/null; then
        return 0
    fi
    if ! git -C "$repo" cat-file -e "$head:$file" 2> /dev/null; then
        echo "命題のファイルが消えた"
        return 0
    fi
    # NULを含むファイルは、行の読み方がawkによって変わるので、読み分けた結果に頼らずに知らせる
    local side
    for side in "$base" "$head"; do
        if [ "$(git -C "$repo" show "$side:$file" | LC_ALL=C tr -cd '\000' | wc -c | tr -d '[:space:]')" != "0" ]; then
            echo "NUL（U+0000）がある（行の読み方が道具によって変わるので、命題の変更を見逃しうる）: ${side}"
            note "$file" 1 "NUL（U+0000）があります。命題が変わっていないかを確かめてください"
        fi
    done
    git -C "$repo" show "$base:$file" | normalize > "$work/old.txt"
    git -C "$repo" show "$head:$file" | normalize > "$work/new.txt"
    grep '^S' "$work/old.txt" | LC_ALL=C sort > "$work/old.s" || true
    grep '^S' "$work/new.txt" | LC_ALL=C sort > "$work/new.s" || true
    local name scope other before after around others line shown=""
    while IFS=$'\t' read -r _ name scope other before; do
        after="$(field "$name" 5)"
        if [ -z "$after" ]; then
            echo "命題が消えた（名前か名前空間が変わった場合を含む）: ${name}"
            show "元" "$before"
            note "$file" 1 "既にある命題（${name}）が消えています。名前を変えただけかどうかを確かめてください"
            continue
        fi
        around="$(field "$name" 3)"
        others="$(field "$name" 4)"
        line="$(awk -F '\t' -v name="$name" '$1 == "L" && $2 == name { print $3; exit }' "$work/new.txt")"
        if [ "$after" != "$before" ]; then
            echo "命題が変わった: ${name}"
            show "元" "$before"
            show "先" "$after"
            note "$file" "${line:-1}" "既にある命題（${name}）が変わっています。命題を弱めていないかを確かめてください"
        fi
        if [ "$around" != "$scope" ] || [ "$others" != "$other" ]; then
            echo "命題に効く行が変わった（variable、open、namespace などは、命題の意味を変えうる）: ${name}"
            # 同じ変わり方が続くときは、初めの命題にだけ、変わる前と後を出す
            if [ "${scope}${other}${around}${others}" != "$shown" ]; then
                show "元" "$scope" "$other"
                show "先" "$around" "$others"
                shown="${scope}${other}${around}${others}"
            fi
            note "$file" "${line:-1}" "既にある命題（${name}）に効く行が変わっています。命題の意味を変えていないかを確かめてください"
        fi
    done < <(LC_ALL=C comm -23 "$work/old.s" "$work/new.s")
    local old_rest new_rest
    old_rest="$(grep '^G' "$work/old.txt" | cut -f2-)"
    new_rest="$(grep '^G' "$work/new.txt" | cut -f2-)"
    if [ "$old_rest" != "$new_rest" ]; then
        echo "決めた形（import、namespace、section、end、open、variable、命題）でない行が変わった（命題の意味を変えうる）"
        show "元" "$old_rest"
        show "先" "$new_rest"
        note "$file" 1 "命題のファイルに書けない行が変わっています。命題の意味を変えていないかを確かめてください"
    fi
    local why
    while IFS=$'\t' read -r _ line why; do
        echo "文字列や注釈の範囲を、文面から決められない書き方がある（命題の変更を見逃しうる）: ${line} 行: ${why}"
        note "$file" "$line" "文字列や注釈の範囲を、文面から決められない書き方です（${why}）。命題が変わっていないかを確かめてください"
    done < <(grep '^X' "$work/new.txt" | head -n 10 || true)
}

# パスは、ASCIIでない文字もそのまま読む（引用符とエスケープで出すと、ファイルを見つけられない）
if ! git -C "$repo" -c core.quotePath=false diff --no-renames --name-only "$base" "$head" -- lean/Challenge > "$work/files.txt"; then
    echo "❌ 変わったファイルの一覧を作れない" >&2
    exit 2
fi

changed=()
details=""
: > "$work/notes.txt"
while IFS= read -r file; do
    [ -n "$file" ] || continue
    reason="$(reasons "$file")"
    if [ -n "$reason" ]; then
        changed+=("$file")
        details="${details}--- ${file}"$'\n'"${reason}"$'\n'
    fi
done < "$work/files.txt"

if [ "${#changed[@]}" -eq 0 ]; then
    echo "✅ 既にある命題（lean/Challenge/）は変わっていない"
    exit 0
fi

message="既にある命題が変わっています。命題を弱めていないかを、人が確かめてください（${#changed[@]} 個のファイル）"
if [ -n "${GITHUB_ACTIONS:-}" ]; then
    echo "::warning title=Leanの命題の変更::${message}"
else
    echo "⚠️  ${message}"
fi
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    { echo "### ⚠️ ${message}"; echo; printf '%s\n' "${changed[@]}" | sed 's/^/- `/; s/$/`/'; } >> "$GITHUB_STEP_SUMMARY"
fi
printf '%s' "$details"
# GitHubでは、変わった命題の始まる行に注釈を付ける（消えた命題は、ファイルの先頭に付ける。消えたファイルには付けられない）
if [ -n "${GITHUB_ACTIONS:-}" ]; then
    while IFS=$'\t' read -r file line text; do
        echo "::warning file=${file},line=${line},title=Leanの命題の変更::${text}"
    done < "$work/notes.txt"
fi
