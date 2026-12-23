#pragma once
#include "../resampler/sinc.hpp"

namespace wave {
struct Status {
    int64_t positionUs, bufferUs, underruns;
    bool playing, ended;
};

// One control producer, one decoder, one render consumer. All timestamps
// are absolute monotonic microseconds at the estimated output (DAC).
class Renderer {
public:
    Renderer(int inputRate, int channels, int64_t frames, int outputRate) :
        input(inputRate), output(outputRate), width(channels), end(frames),
        pages(width), filter(input, output),
        lowAlpha(float(1 - std::exp(-6.2831853*200/output))),
        highAlpha(float(1 - std::exp(-6.2831853*4000/output))) {}

    void schedule(int64_t atUs, int64_t positionUs, bool play) {
        generation.fetch_add(1);
        targetUs.store(atUs);
        target.store(std::clamp<int64_t>(positionUs, 0, end.load()*1000000/input) * input / 1000000);
        start.store(play);
        generation.fetch_add(1);
    }

    void mix(float gain, int channel, float bass, float mid, float treble, float rate, int fadeMs) {
        volume.store(std::clamp(gain, 0.f, 1.f));
        assignment.store(channel);
        low.store(db(bass));
        middle.store(db(mid));
        high.store(db(treble));
        speed.store(std::clamp(rate, .98f, 1.02f));
        fade.store(std::clamp(fadeMs, 4, 5000) * 1000);
    }

    // Called on the decoder thread only. Fill the immediate playback window
    // first, then prime a future seek. Increase read-ahead on starvation.
    int64_t demand() const {
        const int64_t head = cursor.load();
        int ahead = std::min(42, 10 + 4*std::min(8, misses.load()));
        if (auto f = missing(head, 4); f >= 0) return f;
        if (generation.load() != applied.load()) {
            if (auto f = missing(target.load(), ahead); f >= 0) return f;
        }
        return missing(head, ahead);
    }

    bool supply(int64_t first, const float* samples, int count) {
        if (!pages.publish(first, samples, count, cursor.load())) return false;
        if (count < PcmRing::page) end.store(std::min(end.load(), first + count));
        return true;
    }

    Status status(int64_t nowUs) const {
        const auto head = cursor.load();
        const auto endFrame = end.load();
        const auto front = head / PcmRing::page * PcmRing::page;
        int64_t upto = front;
        for (int p = 0; p < PcmRing::slots && upto < endFrame && pages.contains(upto); ++p)
            upto += PcmRing::page;
        auto pos = head * 1000000 / input;
        const bool live = running.load();
        const int64_t projected = renderTimeUs.load();
        if (live) pos += int64_t(std::clamp<int64_t>(nowUs - projected, -1000000, 50000) * speed.load());
        return {std::clamp<int64_t>(pos, 0, endFrame*1000000/input),
                std::max<int64_t>(0,std::min(upto,endFrame)-head)*1000000/input,
                misses.load(), live, finished.load() && nowUs >= eofUs.load()};
    }

    // Interleaved Android or two planar iOS float buffers.
    void render(float* left, float* right, int stride, int frames, int64_t audibleUs) {
        accept();
        const int rampUs = fade.load();
        const float gain = volume.load(), bass = low.load(), mid = middle.load(), treble = high.load();
        const int channel = assignment.load();
        const double step = double(input)/output;
        const float requestedRate = speed.load();
        const auto limit = end.load();
        bool starved = false;
        PcmRing::Reader view(pages);
        for (int n=0; n<frames; ++n) {
            const auto us = audibleUs + int64_t(n)*1000000/output;
            if (pending && us >= action.at) {
                previous = frame;
                blending = playing && action.play;
                playing = action.play;
                frame = action.frame + (playing ? (us - action.at) * (input / 1e6) : 0.);
                envelope = 0;
                pending = false;
                finished.store(false);
                cursor.store(int64_t(frame));
                applied.store(action.id);
            }

            float samples[8]{};
            if (playing && frame >= limit) {
                playing = false;
                eofUs.store(us);
                finished.store(true);
                frame = double(limit);
            }
            if (playing) {
                if (!filter.read(view, frame, width, limit, samples)) {
                    std::fill_n(samples, width, 0.f);
                    starved = true;
                }
                // Only the old timeline is mixed out. Never stall or replay
                // missed pages, which would desynchronize this device.
                const int transition = blending ? 12000 : rampUs;
                envelope = std::min(1.f, envelope + 1000000.f / (output * float(transition)));
                float level = std::min(envelope,float((limit-frame)*1e6/(input*double(rampUs))));
                if (pending && !action.play) level = std::min(level, float(action.at-us)/rampUs);
                for (int c=0; c<width; ++c) samples[c] *= level;
                if (blending && envelope < 1 && previous < limit) {
                    float tail[8]{};
                    if (filter.read(view, previous, width, limit, tail))
                        for (int c=0; c<width; ++c) samples[c] += tail[c]*(1-envelope);
                    previous += step*rate;
                } else blending = false;
                rate += (requestedRate - rate) * .0005;
                frame += step*rate;
            }

            float l = samples[0], r = width>1 ? samples[1] : l;
            const float mono = (l+r)*.5f;
            switch(channel) {
                case 1: r = l; break;
                case 2: l = r; break;
                case 3: l = r = width >= 3 ? samples[2] : mono; break;
                case 4: l = r = width >= 6 ? samples[4] : (l-r)*.5f; break;
                case 5: l = r = width >= 6 ? samples[5] : (r-l)*.5f; break;
                case 6: l = r = width >= 6 ? samples[3] : mono; break;
                default:
                    if (width >= 6) {
                        l = .5f*l + .25f*(samples[2]+samples[4]);
                        r = .5f*r + .25f*(samples[2]+samples[5]);
                    }
            }
            smoothed += (gain-smoothed)*.01f;
            auto eq = [&](float sample, int c) {
                lowPass[c] += lowAlpha*(sample-lowPass[c]);
                highPass[c] += highAlpha*(sample-highPass[c]);
                float value = lowPass[c]*bass;
                if (channel != 6 || width >= 6)
                    value += (highPass[c]-lowPass[c])*mid + (sample-highPass[c])*treble;
                return playing ? std::clamp(smoothed*value, -1.f, 1.f) : 0.f;
            };
            left[n*stride] = eq(l,0);
            right[n*stride] = eq(r,1);
        }
        if (starved) misses.fetch_add(1);
        cursor.store(int64_t(frame));
        renderTimeUs.store(audibleUs + int64_t(frames)*1000000/output);
        running.store(playing);
    }

private:
    const int input, output, width;
    std::atomic<int64_t> end;
    PcmRing pages;
    Sinc filter;
    const float lowAlpha, highAlpha;
    std::atomic<int64_t> cursor{0}, renderTimeUs{0}, eofUs{0}, targetUs{0}, target{0};
    std::atomic<int> generation{0}, applied{0}, assignment{0}, misses{0}, fade{5000};
    std::atomic<bool> start{false}, running{false}, finished{false};
    std::atomic<float> volume{1}, speed{1}, low{1}, middle{1}, high{1};

    // Only accessed on the render thread.
    struct Command { int64_t at, frame; bool play; int id; } action{};
    bool pending=false, playing=false, blending=false;
    double frame=0, previous=0, rate=1;
    float lowPass[2]{}, highPass[2]{}, envelope=0, smoothed=0;

    static float db(float d) { return std::pow(10.f,std::clamp(d,-12.f,12.f)/20); }
    void accept() {
        const int id = generation.load();
        if (id == action.id || (id & 1)) return;
        Command next{targetUs.load(), target.load(), start.load(), id};
        if (id == generation.load()) {
            action = next;
            pending = true;
        }
    }

    int64_t missing(int64_t head, int count) const {
        int64_t base = std::max<int64_t>(0, head - 16) / PcmRing::page * PcmRing::page;
        for (int p = 0; p<count && base < end.load(); ++p, base += PcmRing::page)
            if (!pages.contains(base)) return base;
        return -1;
    }
};
} // namespace wave
