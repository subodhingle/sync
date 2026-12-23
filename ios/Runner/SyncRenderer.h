#import <AVFoundation/AVFoundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface SyncRenderer : NSObject
- (instancetype)initWithRate:(int)rate channels:(int)channels frames:(int64_t)frames output:(int)output NS_SWIFT_NAME(init(rate:channels:frames:output:));
- (AVAudioSourceNode *)makeNode:(AVAudioFormat *)format NS_SWIFT_NAME(makeNode(_:));
- (int64_t)demand;
- (BOOL)supply:(int64_t)frame buffer:(AVAudioPCMBuffer *)buffer;
- (void)setOutputLatency:(int64_t)us fallback:(int64_t)fallback;
- (void)schedule:(int64_t)atUs position:(int64_t)positionUs playing:(BOOL)playing;
- (void)mix:(float)gain channel:(int)channel bass:(float)bass mid:(float)mid treble:(float)treble rate:(float)rate fade:(int)fade;
- (NSDictionary<NSString *,NSNumber *> *)snapshot;
+ (int64_t)nowUs;
@end

NS_ASSUME_NONNULL_END
