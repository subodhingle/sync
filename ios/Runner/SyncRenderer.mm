#import "SyncRenderer.h"
#import <mach/mach_time.h>
#include <memory>
#include "../../native/audio_engine/renderer.hpp"
// Export the same clock ABI through DynamicLibrary.process() on Apple.
#include "../../native/ffi/syncwave.cpp"

namespace {
// Use an app-relative epoch. Only elapsed time between app events can
// reach another participant. Absolute boot-relative ticks remain local.
const uint64_t appStart = mach_absolute_time();
const double usPerTick = [] {
    mach_timebase_info_data_t info{};
    mach_timebase_info(&info);
    return double(info.numer) / (1000.0 * info.denom);
}();
int64_t elapsedUs(uint64_t ticks) { return int64_t((ticks - appStart)*usPerTick); }

struct RenderState {
    wave::Renderer renderer;
    std::atomic<int64_t> hardware{0}, fallback{0}, latency{0};
    int channels;

    RenderState(int rate, int width, int64_t frames, int output):
        renderer(rate,width,frames,output), channels(width) {}
};
}

@implementation SyncRenderer {
    std::shared_ptr<RenderState> _state;
}

- (instancetype)initWithRate:(int)rate channels:(int)channels frames:(int64_t)frames output:(int)output {
    if ((self = [super init]))
        _state = std::make_shared<RenderState>(rate,channels,frames,output);
    return self;
}

+ (int64_t)nowUs { return elapsedUs(mach_absolute_time()); }

- (AVAudioSourceNode *)makeNode:(AVAudioFormat *)format {
    // This block captures shared ownership once at graph construction. No
    // Swift/ObjC calls, allocations, file or network traffic on render.
    auto state = _state;
    return [[AVAudioSourceNode alloc] initWithFormat:format renderBlock:
        ^OSStatus(BOOL *isSilence, const AudioTimeStamp *stamp, AVAudioFrameCount count, AudioBufferList *buffers) {
            if (buffers->mNumberBuffers != 2 || !buffers->mBuffers[0].mData || !buffers->mBuffers[1].mData)
                return kAudio_ParamError;
            const int64_t now = elapsedUs(mach_absolute_time());
            // The HAL render timestamp already includes its queued buffers.
            // Add the separately reported downstream route latency only.
            int64_t target = now + state->fallback.load();
            if (stamp->mFlags & kAudioTimeStampHostTimeValid) {
                auto time = elapsedUs(stamp->mHostTime);
                if (time >= now - 20000 && time < now + 1000000)
                    target = time + state->hardware.load();
            }
            state->latency.store(std::max<int64_t>(0,target-now));
            *isSilence = NO;
            state->renderer.render(static_cast<float*>(buffers->mBuffers[0].mData),
                                   static_cast<float*>(buffers->mBuffers[1].mData),1,int(count),target);
            return noErr;
        }];
}

- (int64_t)demand { return _state->renderer.demand(); }

- (BOOL)supply:(int64_t)frame buffer:(AVAudioPCMBuffer *)buffer {
    if (buffer.format.channelCount != _state->channels || !buffer.format.isInterleaved ||
        buffer.format.commonFormat != AVAudioPCMFormatFloat32) return NO;
    const auto *pcm = static_cast<const float*>(buffer.audioBufferList->mBuffers[0].mData);
    return _state->renderer.supply(frame,pcm,int(buffer.frameLength));
}

- (void)setOutputLatency:(int64_t)us fallback:(int64_t)fallback {
    _state->hardware = us;
    _state->fallback = fallback;
    _state->latency = fallback;
}

- (void)schedule:(int64_t)atUs position:(int64_t)positionUs playing:(BOOL)playing {
    _state->renderer.schedule(atUs,positionUs,playing);
}

- (void)mix:(float)gain channel:(int)channel bass:(float)bass mid:(float)mid treble:(float)treble rate:(float)rate fade:(int)fade {
    _state->renderer.mix(gain,channel,bass,mid,treble,rate,fade);
}

- (NSDictionary<NSString *,NSNumber *> *)snapshot {
    auto s = _state->renderer.status([SyncRenderer nowUs]);
    return @{@"positionUs": @(s.positionUs), @"bufferUs": @(s.bufferUs),
             @"latencyUs": @(_state->latency.load()), @"underruns": @(s.underruns),
             @"playing": @(s.playing), @"ended": @(s.ended)};
}
@end
