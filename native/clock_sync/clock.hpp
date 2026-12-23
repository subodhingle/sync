#pragma once
#include <array>
#include <vector>
#include <cmath>
#include <cstdint>
#include <algorithm>

namespace sw {
struct Point { double time, offset, rtt; };
struct Estimate {
    double epoch = 0, delta = 0, slope = 0, rtt = 0, jitter = 0, confidence = 0;
    int samples = 0;
    double offset(double local) const { return delta + (local - epoch) * slope; }
    double toLocal(double host) const { return epoch+(host-epoch-delta)/(1+slope); }
};
inline double median(std::vector<double> x) {
    std::sort(x.begin(),x.end());
    const auto n = x.size();
    return (x[(n-1)/2]+x[n/2])*.5;
}

// Called outside audio callbacks. Keep recent low-RTT samples AND a history
// of independent epochs so bursts don't dominate the long-term slope.
class Clock {
    std::vector<Point> recent, anchors;
    Estimate estimate;
public:
    const Estimate& result() const { return estimate; }
    bool add(int64_t a,int64_t b,int64_t c,int64_t d) {
        if (d<a || c<b || d-a>4000000) return false;
        const double delay=double(d-a)-double(c-b);
        if(delay<0 || delay>2000000) return false;
        const double now=(double(a)+d)*.5, offset=((double(b)-a)+(double(c)-d))*.5;
        if(!recent.empty() && now<=recent.back().time) return false;
        if(!recent.empty() && now-recent.back().time>30000000) {recent.clear(); anchors.clear();}
        recent.push_back({now,offset,delay});
        if(recent.size()>32) recent.erase(recent.begin());
        auto fast=recent;
        std::sort(fast.begin(),fast.end(),[](auto& l, auto& r){return l.rtt<r.rtt;});
        fast.resize(std::min(fast.size(),std::max<size_t>(4,(fast.size()+2)/3)));
        std::vector<double> offsets,rtts,deviations,times;
        for(auto p:fast){offsets.push_back(p.offset);rtts.push_back(p.rtt);}
        double center=median(offsets),rtt=median(rtts);
        for(auto v:offsets) deviations.push_back(std::abs(v-center));
        double jitter=1.4826*median(deviations);
        offsets.clear();
        for(auto p:fast) if(std::abs(p.offset-center)<=std::max(300.,3.5*jitter)) {
            times.push_back(p.time); offsets.push_back(p.offset);
        }
        if(times.empty()) return false;
        Point anchor{median(times),median(offsets),rtt};
        if(recent.size()>=6 && (anchors.empty() || anchor.time-anchors.back().time>=2500000)){
            anchors.push_back(anchor);
            if(anchors.size()>60) anchors.erase(anchors.begin());
        }
        double slope=0;
        if(anchors.size()>=4 && anchors.back().time-anchors.front().time>=12000000){
            double x=0,y=0,xx=0,xy=0;
            for(auto p:anchors){x+=p.time-now;y+=p.offset;}
            x/=anchors.size(); y/=anchors.size();
            for(auto p:anchors){double dx=p.time-now-x; xx+=dx*dx;xy+=dx*(p.offset-y);}
            slope=std::clamp(xy/xx,-0.0005,0.0005);
        }
        offsets.clear();
        for(auto p:fast) if(std::abs(p.offset-center)<=std::max(300.,3.5*jitter))
            offsets.push_back(p.offset+slope*(now-p.time));
        const double confidence=std::min(1.,recent.size()/20.)/(1+jitter/4000.+rtt/300000.);
        estimate={now,median(offsets),slope,rtt,jitter,confidence,int(recent.size())};
        return true;
    }
};
}
