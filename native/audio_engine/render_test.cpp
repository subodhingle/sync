#ifdef NDEBUG
#undef NDEBUG
#endif
#include "renderer.hpp"
#include <array>
#include <cassert>
#include <iostream>

int main() {
    using wave::PcmRing;
    using wave::Renderer;
    std::array<float, 2*PcmRing::page> silence{};
    Renderer audio(48000,2,48000*60,48000);
    auto refill = [&] {
        for (int i=0; i<100; ++i) {
            const auto offset = audio.demand();
            if (offset<0) return;
            const bool stored = audio.supply(offset,silence.data(),PcmRing::page);
            assert(stored);
        }
        assert(false);
    };
    refill();
    assert(audio.status(0).bufferUs > 500000);
    audio.schedule(2500,0,true);
    audio.render(silence.data(),silence.data()+1,2,120,0);
    assert(!audio.status(2500).playing);
    audio.render(silence.data(),silence.data()+1,2,480,2500);
    assert(audio.status(12500).positionUs == 10000);
    assert(audio.status(12500).playing);
    audio.schedule(17500,15000,false);
    audio.render(silence.data(),silence.data()+1,2,480,12500);
    assert(!audio.status(22500).playing && audio.status(22500).positionUs == 15000);
    audio.schedule(22500,30000000,true);
    refill();
    audio.render(silence.data(),silence.data()+1,2,480,22500);
    assert(audio.status(32500).positionUs == 30010000 && !audio.status(32500).underruns);
    audio.schedule(32500,50000000,true);
    audio.render(silence.data(),silence.data()+1,2,480,32500);
    assert(audio.status(42500).underruns == 1);
    refill();
    audio.render(silence.data(),silence.data()+1,2,480,42500);
    assert(audio.status(52500).positionUs == 50020000 && audio.status(52500).underruns == 1);
    audio.schedule(52500,59995000,true);
    refill();
    audio.render(silence.data(),silence.data()+1,2,480,52500);
    assert(audio.status(62500).ended);
    for (auto v : silence) assert(v==0);

    // Exercise the two-way ring with two distant timeline positions
    // mapping to the very same ring slot.
    PcmRing ring(2);
    assert(ring.publish(0,silence.data(),PcmRing::page,0));
    const auto apart = int64_t(PcmRing::slots)*PcmRing::page;
    assert(ring.publish(apart,silence.data(),PcmRing::page,0));
    assert(ring.contains(0) && ring.contains(apart));
    {
        PcmRing::Reader pinned(ring);
        assert(pinned.at(apart) != nullptr);
        assert(!ring.publish(2*apart,silence.data(),PcmRing::page,0));
    }
    assert(ring.publish(2*apart,silence.data(),PcmRing::page,0));
    assert(!ring.contains(apart) && ring.contains(0));

    // Resample silent 5.1 material for ten seconds across multiple ring wraps.
    // A 60 ms device queues each callback before the target output instant.
    Renderer music(44100,6,44100*15,48000);
    std::array<float, 6*PcmRing::page> pcm{};
    std::array<float,480> left{}, right{};
    music.schedule(1000000,0,true);
    for (int n=0;n<1000;++n) {
        music.mix(.8f,n%7,6,-3,4,1,5000);
        for (auto f=music.demand();f>=0;f=music.demand())
            assert(music.supply(f,pcm.data(),PcmRing::page));
        const int64_t at=1000000+10000*n;
        music.render(left.data(),right.data(),1,480,at);
        auto s=music.status(at+10000-60000);
        assert(s.playing && !s.underruns);
        assert(std::abs(s.positionUs-std::max<int64_t>(0,at+10000-1060000))<=24);
        for (int i=0;i<480;++i) assert(left[i]==0 && right[i]==0);
    }
    // A late command must skip missed frames rather than repeat them.
    music.schedule(10950000,9950000,true);
    music.render(left.data(),right.data(),1,480,11000000);
    assert(std::abs(music.status(11010000).positionUs-10010000)<=24);
    std::cout<<"Silent scheduling, correction, buffering, resampling and EOF tests passed\n";
}
