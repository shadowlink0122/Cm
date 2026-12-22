#pragma once

#include <cstdint>
#include <vector>

namespace cm::mir::opt::iface {

// 有向グラフの強連結成分（Tarjanの方法を再帰なしで行う）。
// 成分は、辺の行き先の成分が先に来る順（呼び出しグラフなら呼び出される側が先）に並ぶ
std::vector<std::vector<uint32_t>> strongly_connected(
    const std::vector<std::vector<uint32_t>>& succ);

}  // namespace cm::mir::opt::iface
