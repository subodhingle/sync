#pragma once
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include "../jitter_buffer/pcm_ring.hpp"

namespace wave {
// Polyphase, normalized Blackman-windowed sinc. Coefficients are computed on
// the control thread. No trig or allocation during the audio callback.
class Sinc {
    static constexpr int phases = 1024, taps = 32;
    std::array<std::array<float, taps>, phases> weights{};
public:
    Sinc(int input, int output) {
        constexpr double pi = 3.141592653589793;
        double cutoff = std::min(1., double(output) / input) * 0.96;
        for (int p = 0; p < phases; ++p) {
            double sum = 0;
            for (int t = 0; t < taps; ++t) {
                const double x = t - (taps / 2 - 1) - double(p)/phases;
                const double a = 2*pi*x/taps;
                const double w = .42 + .5*std::cos(a) + .08*std::cos(2*a);
                const double h = x == 0 ? cutoff : std::sin(pi*cutoff*x)/(pi*x);
                sum += weights[p][t] = float(w*h);
            }
            for (auto& v : weights[p]) v /= float(sum);
        }
    }

    bool read(PcmRing::Reader& view, double position, int channels, int64_t end, float* sample) const {
        const auto frame = int64_t(position);
        const auto& h = weights[int((position - frame) * phases)];
        int64_t first = frame - (taps/2 - 1);
        int t = int(std::max<int64_t>(0, -first));
        while (t < taps && first + t < end) {
            const auto* src = view.at(first + t);
            if (!src) return false;
            const int count = int(std::min<int64_t>({taps - t, end - first - t,
                                      PcmRing::page - (first + t)%PcmRing::page}));
            for (int k = 0; k < count; ++k, ++t) {
                for (int c = 0; c < channels; ++c) sample[c] += h[t]*src[c];
                src += channels;
            }
        }
        return true;
    }
};
} // namespace wave
