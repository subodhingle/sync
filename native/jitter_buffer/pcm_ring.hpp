#pragma once
#include <algorithm>
#include <array>
#include <atomic>
#include <cstdint>
#include <vector>

namespace wave {
// Two-way ring of immutable PCM pages. A decoder can fill a distant seek
// destination while the render thread continues to use the previous window.
class PcmRing {
public:
    static constexpr int page = 4096;
    static constexpr int slots = 48;
    explicit PcmRing(int channels) : stride(channels), pcm(2 * slots * page * channels) {}

    bool contains(int64_t first) const {
        const auto i = index(first);
        return tags[i].first.load() == first || tags[i + slots].first.load() == first;
    }

    // Only the decoder publishes. The reader pins a page during filtering.
    bool publish(int64_t first, const float* src, int count, int64_t current) {
        if (first < 0 || first % page != 0 || count < 0 || count > page) return false;
        if (contains(first)) return true;
        auto i = index(first);
        if (tags[i].first.load() >= std::max<int64_t>(0, current - page) &&
            tags[i].first.load() < current + int64_t(slots-1)*page) i += slots;
        auto& tag = tags[i];
        if (tag.busy.exchange(true)) return false;
        tag.first.store(-1);
        auto dst = pcm.data() + i * page * stride;
        if (count) std::copy_n(src, count * stride, dst);
        std::fill(dst + count * stride, dst + page * stride, 0.f);
        tag.first.store(first);
        tag.busy.store(false);
        return true;
    }

    class Reader {
    public:
        explicit Reader(PcmRing& storage) : ring(storage) {}
        Reader(const Reader&) = delete;
        ~Reader() { release(); }
        const float* at(int64_t frame) {
            auto base = frame / page * page;
            if (base != first) {
                release();
                auto i = index(base);
                if (ring.tags[i].first.load() != base) i += slots;
                auto& tag = ring.tags[i];
                if (tag.busy.exchange(true)) return nullptr;
                if (tag.first.load() != base) {
                    tag.busy.store(false);
                    return nullptr;
                }
                first = base;
                held = i;
            }
            return ring.pcm.data() + (held * page + (frame - first)) * ring.stride;
        }
    private:
        void release() {
            if (held >= 0) ring.tags[held].busy.store(false);
            held = -1;
            first = -1;
        }
        int64_t first = -1;
        int held = -1;
        PcmRing& ring;
    };

private:
    static int index(int64_t first) { return int(first / page % slots); }
    struct Tag {
        std::atomic<int64_t> first{-1};
        std::atomic<bool> busy{false};
    };
    const int stride;
    std::vector<float> pcm;
    std::array<Tag, slots * 2> tags;
};
} // namespace wave
