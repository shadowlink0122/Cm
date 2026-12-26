// MIR lowering - インターフェース値が所有するbox（値upcastでヒープへ実体化したペイロード）の関数単位の追跡状態（処理はownership.cpp）
#pragma once

#include "internal/mir/nodes.hpp"

#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace cm::mir::iface {

struct BoxOwnershipState {
    // 値upcastで作った新しいboxの所有者候補への書き込み。
    // 所有フラグは偽で発行し、関数のlowering完了時に所有を確定できたものだけ真へ書き換える
    struct OwnedWrite {
        LocalId owner;
        // boxを指す値upcastの一時（書き込み以外に使われていれば、boxを他所と共有しているため所有しない）
        LocalId box;
        const MirStatement* write;
        MirStatement* set_flag;
    };
    // moveで別の所有者候補から所有を引き継ぐ書き込み（引き継ぎ先の所有を確定できなければ所有フラグを偽へ書き換える）
    struct Transfer {
        LocalId owner;
        LocalId source;
        const MirStatement* write;
        MirStatement* take_flag;
    };

    // 所有者候補（let宣言したインターフェース型ローカル）→ 所有フラグのローカル
    std::unordered_map<LocalId, LocalId> flags;
    // 所有者候補への書き込み文（これ以外の書き込みがあれば所有を確定しない）
    std::unordered_set<const MirStatement*> owner_writes;
    std::vector<OwnedWrite> owned_writes;
    std::vector<Transfer> transfers;
    // boxを破棄する呼び出しを終端に持つブロック（所有を確定できなかった所有者候補の分は関数のlowering完了時に取り除く）
    std::vector<std::pair<LocalId, BlockId>> drop_blocks;
};

}  // namespace cm::mir::iface
