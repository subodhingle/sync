#include "../clock_sync/clock.hpp"
#include <random>
#include <iostream>
#include <iomanip>
#include <stdexcept>

static void check(bool pass) { if(!pass) throw std::runtime_error("timing invariant failed"); }
int main(){
    sw::Clock simple;
    check(simple.add(0,1100,1200,300));
    check(simple.result().rtt==200 && simple.result().delta==1000);
    check(!simple.add(0,1100,1200,300));
    check(!simple.add(100,90,80,130));
    check(!simple.add(100,100,130,110));
    std::mt19937 rng(17133);
    std::uniform_real_distribution<double> uniform;
    std::cout<<"oneWayMs lossPercent clients estimates medianMs p95Ms maxMs\n";
    for(int ms:{1,5,20,50,100,200}) for(int loss:{0,5,10}){
        std::vector<double> errors;
        for(int device=0;device<9;++device){
            sw::Clock model;
            const double drift=(device-4)*34.e-6;
            const int output=15000+device*30000;
            auto host=[&](int64_t local){return int64_t(local*(1+drift)+41284568+device*140000);};
            auto delay=[&](){return int64_t(ms*1000*(1+uniform(rng)*.2)+(uniform(rng)<.03?50000:0));};
            int64_t epoch=0;
            for(int i=0; epoch<3600000000LL; ++i){
                epoch+=i<40?500000:1000000;
                if(epoch>800000000 && epoch<840000000)continue;
                if(uniform(rng)*100<loss) continue;
                int64_t t1=epoch,t2=host(t1+delay()),t3=t2+300,t4=t1+(t2-host(t1))+300+delay();
                if(i%351==200){t2+=60000;t3+=60000;}
                if(!model.add(t1,t2,t3,t4)) continue;
                auto m=model.result();
                if(m.samples<20)continue;
                auto target=host(epoch+1700000);
                auto render=int64_t(std::round(m.toLocal(target)))-output;
                errors.push_back(std::abs(double(host(render+output)-target))/1000.);
            }
            if(ms==1) check(std::abs(model.result().slope-drift)<5e-6);
        }
        std::sort(errors.begin(),errors.end());
        auto n=errors.size();check(n>24000);
        std::cout<<ms<<" "<<loss<<" 9 "<<n<<std::fixed<<std::setprecision(3)<<" "<<errors[n/2]<<" "<<errors[n*95/100]<<" "<<errors.back()<<"\n";
        check(errors[n*95/100]<ms*.07+.2);
    }
}
