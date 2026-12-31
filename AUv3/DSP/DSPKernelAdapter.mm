#import "DSPKernelAdapter.h"
#import "DSPKernel.hpp"

#include <algorithm>
#include <cstring>
#include <memory>
#include <vector>

namespace {
struct RenderState {
    sax64::DSPKernel kernel;
    std::vector<float> scratchL;
    std::vector<float> scratchR;
};

void handleEvent(sax64::DSPKernel &kernel, const AURenderEvent *event) {
    switch (event->head.eventType) {
        case AURenderEventMIDI: {
            const AUMIDIEvent &midi = event->MIDI;
            if (midi.length >= 1 && midi.length <= 3) {
                kernel.handleMIDI(midi.data[0],
                                  midi.length > 1 ? midi.data[1] : 0,
                                  midi.length > 2 ? midi.data[2] : 0);
            }
            break;
        }
        case AURenderEventParameter:
        case AURenderEventParameterRamp:
            if (event->parameter.parameterAddress == 0) kernel.setMasterGain(event->parameter.value);
            break;
        default:
            break;
    }
}
} // namespace

@implementation DSPKernelAdapter {
    std::unique_ptr<RenderState> _state;
}

- (instancetype)init {
    if ((self = [super init])) {
        _state = std::make_unique<RenderState>();
    }
    return self;
}

- (void)prepareWithSampleRate:(double)sampleRate maximumFrames:(AUAudioFrameCount)maximumFrames {
    _state->scratchL.assign(maximumFrames, 0.0f);
    _state->scratchR.assign(maximumFrames, 0.0f);
    _state->kernel.prepare(sampleRate);
}

- (void)releaseResources {
    _state->kernel.collectGarbage();
}

- (AUInternalRenderBlock)internalRenderBlock {
    RenderState *state = _state.get(); // pointeur brut : pas de retain/release au rendu

    return ^AUAudioUnitStatus(AudioUnitRenderActionFlags *actionFlags,
                              const AudioTimeStamp *timestamp,
                              AUAudioFrameCount frameCount,
                              NSInteger outputBusNumber,
                              AudioBufferList *outputData,
                              const AURenderEvent *realtimeEventListHead,
                              AURenderPullInputBlock __unsafe_unretained pullInputBlock) {
        if (frameCount > state->scratchL.size()) return kAudioUnitErr_TooManyFramesToProcess;
        const UInt32 buffers = outputData->mNumberBuffers;
        if (buffers == 0) return noErr;

        float *scratchL = state->scratchL.data();
        float *scratchR = state->scratchR.data();
        float *outL = scratchL;
        float *outR = scratchR;

        // L'hôte peut fournir des pointeurs nuls : on prête alors nos tampons.
        for (UInt32 b = 0; b < buffers && b < 2; ++b) {
            AudioBuffer &buffer = outputData->mBuffers[b];
            if (buffer.mData == nullptr) buffer.mData = (b == 0) ? scratchL : scratchR;
            buffer.mDataByteSize = frameCount * sizeof(float);
        }
        if (buffers >= 2) {
            outL = static_cast<float *>(outputData->mBuffers[0].mData);
            outR = static_cast<float *>(outputData->mBuffers[1].mData);
        }

        sax64::DSPKernel &kernel = state->kernel;
        kernel.beginRender();

        // Rendu découpé aux positions exactes des événements MIDI.
        const AUEventSampleTime bufferStart = static_cast<AUEventSampleTime>(timestamp->mSampleTime);
        const AURenderEvent *event = realtimeEventListHead;
        AUAudioFrameCount done = 0;
        while (done < frameCount) {
            while (event != nullptr && event->head.eventSampleTime - bufferStart <= (AUEventSampleTime)done) {
                handleEvent(kernel, event);
                event = event->head.next;
            }
            AUAudioFrameCount next = frameCount;
            if (event != nullptr) {
                const AUEventSampleTime offset = event->head.eventSampleTime - bufferStart;
                if (offset < (AUEventSampleTime)frameCount) next = static_cast<AUAudioFrameCount>(offset);
            }
            kernel.render(outL + done, outR + done, static_cast<int>(next - done));
            done = next;
        }
        while (event != nullptr) {
            handleEvent(kernel, event);
            event = event->head.next;
        }
        kernel.endRender();

        if (buffers == 1) { // sortie mono : mixage
            float *mono = static_cast<float *>(outputData->mBuffers[0].mData);
            for (AUAudioFrameCount i = 0; i < frameCount; ++i) mono[i] = 0.5f * (outL[i] + outR[i]);
        }
        for (UInt32 b = 2; b < buffers; ++b) {
            if (outputData->mBuffers[b].mData != nullptr) {
                std::memset(outputData->mBuffers[b].mData, 0, outputData->mBuffers[b].mDataByteSize);
            }
        }
        return noErr;
    };
}

- (void)setSampleForPad:(NSInteger)pad left:(const float *)left right:(const float *)right
                 frames:(NSInteger)frames sampleRate:(double)sampleRate {
    _state->kernel.setSample((int)pad, left, right, (size_t)std::max<NSInteger>(frames, 0), sampleRate);
}
- (void)clearSampleForPad:(NSInteger)pad { _state->kernel.clearSample((int)pad); }
- (void)setParametersForPad:(NSInteger)pad mode:(NSInteger)mode choke:(NSInteger)choke
                       gain:(float)gain trimStart:(float)trimStart trimEnd:(float)trimEnd {
    _state->kernel.setPadParams((int)pad, static_cast<sax64::PlayMode>(mode), (int)choke, gain, trimStart, trimEnd);
}
- (void)mapNote:(NSInteger)note toPad:(NSInteger)pad { _state->kernel.setNoteMapping((int)note, (int)pad); }
- (void)setOctaveOffset:(NSInteger)octaves { _state->kernel.setOctaveOffset((int)octaves); }
- (float)masterGain { return _state->kernel.masterGain(); }
- (void)setMasterGain:(float)gain { _state->kernel.setMasterGain(gain); }
- (uint64_t)activeMask { return _state->kernel.activeMask(); }
- (void)triggerPad:(NSInteger)pad velocity:(NSInteger)velocity { _state->kernel.trigger((int)pad, (int)velocity); }
- (void)releasePad:(NSInteger)pad { _state->kernel.release((int)pad); }
- (void)stopAll { _state->kernel.stopAll(); }
- (void)armLearn:(BOOL)armed { _state->kernel.armLearn(armed); }
- (NSInteger)takeLearnedNote { return _state->kernel.takeLearnedNote(); }
- (void)collectGarbage { _state->kernel.collectGarbage(); }

@end
