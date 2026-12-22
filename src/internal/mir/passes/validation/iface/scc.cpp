#include "internal/mir/passes/validation/iface/scc.hpp"

#include <algorithm>
#include <cstddef>

namespace cm::mir::opt::iface {

std::vector<std::vector<uint32_t>> strongly_connected(
    const std::vector<std::vector<uint32_t>>& succ) {
    const size_t n = succ.size();
    std::vector<int64_t> index(n, -1);
    std::vector<int64_t> low(n, 0);
    std::vector<char> on_stack(n, 0);
    std::vector<uint32_t> stack;
    std::vector<std::vector<uint32_t>> components;
    int64_t counter = 0;

    struct Frame {
        uint32_t v;
        size_t next;
    };
    std::vector<Frame> frames;
    for (uint32_t root = 0; root < n; ++root) {
        if (index[root] >= 0) {
            continue;
        }
        index[root] = low[root] = counter++;
        stack.push_back(root);
        on_stack[root] = 1;
        frames.push_back(Frame{root, 0});
        while (!frames.empty()) {
            const uint32_t v = frames.back().v;
            if (frames.back().next < succ[v].size()) {
                const uint32_t w = succ[v][frames.back().next++];
                if (w >= n) {
                    continue;
                }
                if (index[w] < 0) {
                    index[w] = low[w] = counter++;
                    stack.push_back(w);
                    on_stack[w] = 1;
                    frames.push_back(Frame{w, 0});
                } else if (on_stack[w]) {
                    low[v] = std::min(low[v], index[w]);
                }
                continue;
            }
            frames.pop_back();
            if (!frames.empty()) {
                const uint32_t parent = frames.back().v;
                low[parent] = std::min(low[parent], low[v]);
            }
            if (low[v] == index[v]) {
                std::vector<uint32_t> component;
                uint32_t w = 0;
                do {
                    w = stack.back();
                    stack.pop_back();
                    on_stack[w] = 0;
                    component.push_back(w);
                } while (w != v);
                components.push_back(std::move(component));
            }
        }
    }
    return components;
}

}  // namespace cm::mir::opt::iface
