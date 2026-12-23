#include <jni.h>
#include <oboe/Oboe.h>
#include <time.h>
#include <memory>
#include "audio_engine/renderer.hpp"

namespace {
int64_t now() {
    timespec ts{};
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000000LL + ts.tv_nsec / 1000;
}

struct Playback final : oboe::AudioStreamDataCallback, oboe::AudioStreamErrorCallback {
    std::unique_ptr<wave::Renderer> engine;
    int output = 0;
    int64_t frames = 0;
    std::atomic<int64_t> epochUs{0}, latencyUs{0};
    std::atomic<bool> disconnected{false};

    bool onError(oboe::AudioStream*, oboe::Result) override {
        // Serialize close and reopen with clock queries on the worker.
        disconnected.store(true);
        return true;
    }

    oboe::DataCallbackResult onAudioReady(oboe::AudioStream*, void* data, int32_t count) override {
        auto* out = static_cast<float*>(data);
        const auto tick = now();
        const auto epoch = epochUs.load();
        auto first = epoch ? epoch + frames*1000000LL/output : tick + latencyUs.load();
        if (first < tick || first - tick > 1000000) first = tick + latencyUs.load();
        if (epoch) latencyUs.store(first - tick);
        engine->render(out, out+1, 2, count, first);
        frames += count;
        return oboe::DataCallbackResult::Continue;
    }
};

struct Output {
    const int channels;
    std::shared_ptr<Playback> player = std::make_shared<Playback>();
    std::shared_ptr<oboe::AudioStream> stream;
    int64_t nextPoll = 0;
    int xruns = 0, lastDevice = 0;
    bool idle = false;

    explicit Output(int width): channels(width) {}
    ~Output() { close(); }

    void close() {
        if (stream) {
            stream->requestStop();
            stream->close();
            stream.reset();
        }
    }

    bool open(int input = 0, int64_t frames = 0) {
        close();
        oboe::AudioStreamBuilder builder;
        builder.setDirection(oboe::Direction::Output);
        builder.setPerformanceMode(oboe::PerformanceMode::LowLatency);
        builder.setUsage(oboe::Usage::Media);
        builder.setContentType(oboe::ContentType::Music);
        builder.setSharingMode(oboe::SharingMode::Shared);
        builder.setChannelCount(2);
        builder.setFormat(oboe::AudioFormat::Float);
        builder.setFormatConversionAllowed(true);
        builder.setDataCallback(player);
        builder.setErrorCallback(player);
        if (player->output) {
            builder.setSampleRate(player->output);
            builder.setSampleRateConversionQuality(oboe::SampleRateConversionQuality::High);
        }
        if (builder.openStream(stream) != oboe::Result::OK) return false;
        player->output = stream->getSampleRate();
        player->latencyUs.store(stream->getBufferSizeInFrames()*1000000LL/player->output);
        player->frames = 0;
        player->epochUs = 0;
        player->disconnected = false;
        xruns = 0;
        if (!player->engine)
            player->engine = std::make_unique<wave::Renderer>(input, channels, frames, player->output);
        return stream->requestStart() == oboe::Result::OK;
    }

    // getTimestamp() can block on older devices. Run it on the decoder
    // worker. AAudio frame indices and System.nanoTime share MONOTONIC.
    bool poll() {
        if (idle) return true;
        if (player->disconnected.load() || !stream) {
            if (!open()) { close(); return false; }
        }
        const auto tick = now();
        if (tick < nextPoll) return true;
        lastDevice = stream->getDeviceId();
        nextPoll = tick+50000;
        auto timestamp = stream->getTimestamp(CLOCK_MONOTONIC);
        if (timestamp) {
            const auto stamp = timestamp.value();
            const auto offset = stamp.timestamp / 1000 - stamp.position*1000000LL/player->output;
            if (offset > 0) player->epochUs.store(offset);
        }
        auto count = stream->getXRunCount();
        if (count && count.value() > xruns) {
            xruns = count.value();
            const int burst = stream->getFramesPerBurst();
            const int size = stream->getBufferSizeInFrames();
            if (size < burst*8) stream->setBufferSizeInFrames(size+burst);
        }
        return true;
    }
};

Output* audio(jlong handle) { return reinterpret_cast<Output*>(handle); }
} // namespace

#define SW_JNI(name) extern "C" JNIEXPORT
#define METHOD(name) JNICALL Java_io_syncwave_syncwave_NativeAudio_##name

SW_JNI(create) jlong METHOD(create)(JNIEnv*, jobject, jint rate, jint width, jlong frames) {
    if (rate < 8000 || rate > 384000 || width <= 0 || width > 8 || frames <= 0) return 0;
    auto output = std::make_unique<Output>(width);
    return output->open(rate,frames) ? reinterpret_cast<jlong>(output.release()) : 0;
}
SW_JNI(close) void METHOD(close)(JNIEnv*, jobject, jlong handle) {
    delete audio(handle);
}
SW_JNI(idle) void METHOD(idle)(JNIEnv*, jobject, jlong handle) {
    auto* output = audio(handle);
    output->idle = true;
    output->close();
}
SW_JNI(schedule) jboolean METHOD(schedule)(JNIEnv*, jobject, jlong handle, jlong at, jlong position, jboolean play) {
    auto* output = audio(handle);
    output->player->engine->schedule(at,position,play);
    if (output->idle) {
        if (!output->open()) return false;
        output->idle = false;
    }
    return true;
}
SW_JNI(mix) void METHOD(mix)(JNIEnv*, jobject, jlong handle, jfloat gain, jint channel,
                        jfloat bass, jfloat mid, jfloat treble, jfloat rate, jint fade) {
    audio(handle)->player->engine->mix(gain,channel,bass,mid,treble,rate,fade);
}
SW_JNI(demand) jlong METHOD(demand)(JNIEnv*, jobject, jlong handle) {
    auto* output = audio(handle);
    return output->poll() ? output->player->engine->demand() : -2;
}
SW_JNI(supply) jboolean METHOD(supply)(JNIEnv* env, jobject, jlong handle, jlong frame,
                             jfloatArray pcm, jint count) {
    auto* output = audio(handle);
    if (count < 0 || count > wave::PcmRing::page || env->GetArrayLength(pcm) < count * output->channels) return false;
    auto* samples = env->GetFloatArrayElements(pcm, nullptr);
    if (!samples) return false;
    bool ok = output->player->engine->supply(frame,samples,count);
    env->ReleaseFloatArrayElements(pcm,samples,JNI_ABORT);
    return ok;
}
SW_JNI(status) jlongArray METHOD(status)(JNIEnv* env, jobject, jlong handle) {
    auto* output = audio(handle);
    const auto status = output->player->engine->status(now());
    const jlong values[] = {status.positionUs, status.playing, output->player->latencyUs.load(),
        status.bufferUs, status.underruns+output->xruns, status.ended,
        output->stream ? output->stream->getDeviceId() : output->lastDevice};
    auto result = env->NewLongArray(7);
    if (result) env->SetLongArrayRegion(result,0,7,values);
    return result;
}
