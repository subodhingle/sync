#include "../clock_sync/clock.hpp"
#if defined(_WIN32)
#define SW extern "C" __declspec(dllexport)
#else
#define SW extern "C" __attribute__((visibility("default"),used))
#endif
SW sw::Clock* sw_create() { return new sw::Clock; }
SW void sw_destroy(sw::Clock* clock) { delete clock; }
SW int32_t sw_sample(sw::Clock* clock,int64_t a,int64_t b,int64_t c,int64_t d,double* out) {
    if (!clock->add(a,b,c,d)) return 0;
    auto e=clock->result();
    out[0]=e.epoch;out[1]=e.delta;out[2]=e.slope;out[3]=e.rtt;
    out[4]=e.jitter;out[5]=e.confidence;
    return e.samples;
}
