#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>

NS_ASSUME_NONNULL_BEGIN

/// Pont Objective-C entre Swift et le moteur C++. Le bloc de rendu est écrit
/// en Objective-C++ pour qu'aucun code Swift ne tourne sur le thread audio.
@interface DSPKernelAdapter : NSObject

- (void)prepareWithSampleRate:(double)sampleRate maximumFrames:(AUAudioFrameCount)maximumFrames;
- (void)releaseResources;
- (AUInternalRenderBlock)internalRenderBlock;

- (void)setSampleForPad:(NSInteger)pad
                   left:(const float *)left
                  right:(nullable const float *)right
                 frames:(NSInteger)frames
             sampleRate:(double)sampleRate
    NS_SWIFT_NAME(setSample(pad:left:right:frames:sampleRate:));
- (void)clearSampleForPad:(NSInteger)pad NS_SWIFT_NAME(clearSample(pad:));
- (void)setParametersForPad:(NSInteger)pad
                       mode:(NSInteger)mode
                      choke:(NSInteger)choke
                       gain:(float)gain
                  trimStart:(float)trimStart
                    trimEnd:(float)trimEnd
    NS_SWIFT_NAME(setParameters(pad:mode:choke:gain:trimStart:trimEnd:));
- (void)mapNote:(NSInteger)note toPad:(NSInteger)pad;
- (void)setOctaveOffset:(NSInteger)octaves;

@property (nonatomic) float masterGain;
@property (nonatomic, readonly) uint64_t activeMask;

- (void)triggerPad:(NSInteger)pad velocity:(NSInteger)velocity;
- (void)releasePad:(NSInteger)pad;
- (void)stopAll;
- (void)armLearn:(BOOL)armed;
- (NSInteger)takeLearnedNote;
- (void)collectGarbage;

@end

NS_ASSUME_NONNULL_END
