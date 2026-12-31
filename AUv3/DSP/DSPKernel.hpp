#pragma once
// Moteur audio C++ pur (aucune dépendance Apple) : testable sur n'importe quelle machine.
//
// Règles temps réel :
//  - beginRender / handleMIDI / render / endRender : thread audio, sans allocation ni verrou.
//  - setSample / collectGarbage : threads de contrôle (mutex entre eux, jamais côté audio).
//  - trigger / release : un seul thread producteur (le thread principal / UI).

#include <array>
#include <atomic>
#include <cstddef>
#include <cstdint>
#include <memory>
#include <mutex>
#include <vector>

namespace sax64 {

constexpr int kPadCount = 64;
constexpr int kVoiceCount = 128;
constexpr int kCommandCapacity = 256; // puissance de 2

enum class PlayMode : int { OneShot = 0, Gate = 1, Loop = 2 };

struct Sample {
    uint64_t id = 0;
    std::vector<float> left;
    std::vector<float> right;   // vide si mono
    double sampleRate = 44100.0;
};

class DSPKernel {
public:
    DSPKernel();
    ~DSPKernel();
    DSPKernel(const DSPKernel&) = delete;
    DSPKernel& operator=(const DSPKernel&) = delete;

    // Contrôle
    void prepare(double hostSampleRate);      // uniquement hors rendu
    void setSample(int pad, const float* left, const float* right, size_t frames, double sampleRate);
    void clearSample(int pad);
    void collectGarbage();
    void setPadParams(int pad, PlayMode mode, int chokeGroup, float gain, float trimStart, float trimEnd);
    void setNoteMapping(int note, int pad);   // pad = -1 : note ignorée
    void setOctaveOffset(int octaves);
    void setMasterGain(float gain);
    float masterGain() const;

    // UI
    void trigger(int pad, int velocity);
    void release(int pad);
    void stopAll();
    void armLearn(bool armed);
    int takeLearnedNote();                    // -1 si aucune
    uint64_t activeMask() const;

    // Thread audio
    void beginRender();
    void handleMIDI(uint8_t status, uint8_t data1, uint8_t data2);
    void render(float* outL, float* outR, int frames); // écrit (remplace) la sortie
    void endRender();

private:
    struct PadState {
        std::atomic<Sample*> sample{nullptr};
        std::atomic<int> mode{0};
        std::atomic<int> choke{0};
        std::atomic<float> gain{1.0f};
        std::atomic<float> trimStart{0.0f};
        std::atomic<float> trimEnd{1.0f};
    };
    struct Voice {
        bool active = false;
        bool releasing = false;
        bool looping = false;
        int pad = 0;
        uint64_t sampleId = 0;
        uint64_t age = 0;
        double position = 0.0;
        float velocity = 1.0f;
        float envelope = 0.0f;
        float releaseStep = 0.0f;
    };
    struct Command { uint8_t type; uint8_t pad; uint8_t velocity; };
    struct Retired { std::unique_ptr<Sample> sample; uint64_t sequence; };

    void noteOn(int pad, int velocity);
    void noteOff(int pad);
    void startVoice(int pad, int velocity, PlayMode mode);
    void releaseVoice(Voice& v, float seconds);
    void releaseAll(float seconds);
    void renderVoice(Voice& v, float* outL, float* outR, int frames, float master);
    void pushCommand(Command c);
    void publishActivity();
    void swapSample(int pad, Sample* next);
    void collectLocked();

    std::array<PadState, kPadCount> pads_;
    std::array<Voice, kVoiceCount> voices_;
    std::array<std::atomic<int>, 128> noteToPad_;
    std::array<Command, kCommandCapacity> commands_{};
    std::atomic<uint32_t> commandHead_{0};
    std::atomic<uint32_t> commandTail_{0};
    std::atomic<bool> stopRequested_{false};
    std::atomic<bool> learnArmed_{false};
    std::atomic<int> learnedNote_{-1};
    std::atomic<int> octaveOffset_{0};
    std::atomic<float> masterGain_{0.8f};
    std::atomic<uint64_t> activeMask_{0};
    std::atomic<uint64_t> renderSequence_{0};  // impair = rendu en cours
    std::atomic<uint64_t> nextSampleId_{1};
    double hostSampleRate_ = 44100.0;
    uint64_t voiceClock_ = 0;
    std::mutex controlMutex_;
    std::vector<Retired> retired_;
};

} // namespace sax64
