#pragma once

// ============================================================
// 展開後ソースの位置から元ソース位置への索引
// import連結後のソース（診断のSpanが指す座標系）のバイトオフセットを、source_mapで元ファイル・行・列へ写像する。
// モジュール展開で同じ宣言が複数回出力される場合に、それらが同じ元宣言の再出現なのか、別々に書かれた宣言なのかを判定する用途に使う
// ============================================================

#include "internal/base/source/map.hpp"

#include <algorithm>
#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

namespace cm {

class SourceOriginIndex {
   public:
    // code: 展開後ソース本文。source_map: 展開後の行から元ファイル・行への写像（nullptrなら展開後の行・列をそのまま使う）
    // source_mapは本索引より長く生存している必要がある
    SourceOriginIndex(const std::string& code, const SourceMap* source_map)
        : source_map_(source_map) {
        line_starts_.push_back(0);
        for (size_t i = 0; i < code.size(); ++i) {
            if (code[i] == '\n') {
                line_starts_.push_back(static_cast<uint32_t>(i + 1));
            }
        }
    }

    // オフセットの元ソース位置を「ファイル:行:列」のキー文字列で返す
    std::string key(uint32_t offset) const {
        // offset以下で最大の行頭を探す（先頭要素は0なので必ず見つかる）
        const auto it = std::upper_bound(line_starts_.begin(), line_starts_.end(), offset);
        const size_t line_index = static_cast<size_t>(it - line_starts_.begin()) - 1;
        const uint32_t column = offset - line_starts_[line_index] + 1;
        if (source_map_ && line_index < source_map_->size()) {
            const auto& entry = (*source_map_)[line_index];
            return entry.original_file + ":" + std::to_string(entry.original_line) + ":" +
                   std::to_string(column);
        }
        return ":" + std::to_string(line_index + 1) + ":" + std::to_string(column);
    }

   private:
    std::vector<uint32_t> line_starts_;  // 展開後ソースの各行の開始オフセット
    const SourceMap* source_map_;
};

}  // namespace cm
