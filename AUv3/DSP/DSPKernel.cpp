#include "DSPKernel.hpp"

#include <algorithm>
#include <cmath>
#include <cstring>

namespace sax64 {

namespace {
constexpr float kAttackSeconds = 0.002f;
constexpr float kReleaseSeconds = 0.015f;
constexpr float kChokeSeconds = 0.006f;
constexpr double kEdgeFadeSeconds = 0.003;

inline bool validPad(int pad) { return pad >= 0 && pad < kPadCount; }
inline float clampf(float v, float lo, float hi) { return v < lo ? lo : (v > hi ? hi : v); }

inline float hermite(const float* d, long frames, double position) {
    const long i1 = static_cast<long>(position);
    const float t = static_cast<float>(position - static_cast<double>(i1));
    const long last = frames - 1;
    const float y0 = d[std::max(i1 - 1, 0L)];
    const float y1 = d[std::min(i1, last)];
    const float y2 = d[std::min(i1 + 1, last)];
    const float y3 = d[std::min(i1 + 2, last)];
    const float c1 = 0.5f * (y2 - y0);
    const float c2 = y0 - 2.5f * y1 + 2.0f * y2 - 0.5f * y3;
    const float c3 = 0.5f * (y3 - y0) + 1.5f * (y1 - y2);
    return ((c3 * t + c2) * t + c1) * t + y1;
}
} // namespace

DSPKernel::DSPKernel() {
    for (auto& n : noteToPad_) n.store(-1);
}

DSPKernel::~DSPKernel() {
    for (auto& p : pads_) delete p.sample.exchange(nullptr);
}

void DSPKernel::prepare(double hostSampleRate) {
    hostSampleRate_ = hostSampleRate > 0 ? hostSampleRate : 44100.0;
    for (auto& v : voices_) v = Voice{};
    commandTail_.store(commandHead_.load());
    stopRequested_.store(false);
    activeMask_.store(0);
}

void DSPKernel::setSample(int pad, const float* left, const float* right, size_t frames, double sampleRate) {
    if (!validPad(pad)) return;
    if (left == nullptr || frames < 2 || sampleRate <= 0) { clearSample(pad); return; }
    auto s = std::make_unique<Sample>();
    s->id = nextSampleId_.fetch_add(1);
    s->left.assign(left, left + frames);
    if (right != nullptr) s->right.assign(right, right + frames);
    s->sampleRate = sampleRate;
    swapSample(pad, s.release());
}

void DSPKernel::clearSample(int pad) {
    if (validPad(pad)) swapSample(pad, nullptr);
}

void DSPKernel::swapSample(int pad, Sample* next) {
    std::lock_guard<std::mutex> lock(controlMutex_);
    Sample* old = pads_[pad].sample.exchange(next);
    if (old != nullptr) retired_.push_back({std::unique_ptr<Sample>(old), renderSequence_.load()});
    collectLocked();
}

void DSPKernel::collectGarbage() {
    std::lock_guard<std::mutex> lock(controlMutex_);
    collectLocked();
}

// Un ancien sample est libérable si aucun rendu n'était en cours lors du retrait,
// ou si ce rendu est terminé. Les voix ne gardent jamais de pointeur entre deux rendus.
void DSPKernel::collectLocked() {
    const uint64_t now = renderSequence_.load();
    retired_.erase(std::remove_if(retired_.begin(), retired_.end(), [now](const Retired& r) {
        return (r.sequence & 1u) == 0 || r.sequence != now;
    }), retired_.end());
}

void DSPKernel::setPadParams(int pad, PlayMode mode, int chokeGroup, float gain, float trimStart, float trimEnd) {
    if (!validPad(pad)) return;
    auto& p = pads_[pad];
    p.mode.store(static_cast<int>(mode));
    p.choke.store(chokeGroup);
    p.gain.store(clampf(gain, 0.0f, 2.0f));
    p.trimStart.store(clampf(trimStart, 0.0f, 1.0f));
    p.trimEnd.store(clampf(trimEnd, 0.0f, 1.0f));
}

void DSPKernel::setNoteMapping(int note, int pad) {
    if (note >= 0 && note < 128) noteToPad_[note].store(validPad(pad) ? pad : -1);
}
void DSPKernel::setOctaveOffset(int octaves) { octaveOffset_.store(octaves); }
void DSPKernel::setMasterGain(float gain) { masterGain_.store(clampf(gain, 0.0f, 1.5f)); }
float DSPKernel::masterGain() const { return masterGain_.load(); }

void DSPKernel::pushCommand(Command c) {
    const uint32_t head = commandHead_.load(std::memory_order_relaxed);
    if (head - commandTail_.load(std::memory_order_acquire) >= kCommandCapacity) return;
    commands_[head % kCommandCapacity] = c;
    commandHead_.store(head + 1, std::memory_order_release);
}

void DSPKernel::trigger(int pad, int velocity) {
    if (validPad(pad)) pushCommand({1, static_cast<uint8_t>(pad), static_cast<uint8_t>(velocity)});
}
void DSPKernel::release(int pad) {
    if (validPad(pad)) pushCommand({0, static_cast<uint8_t>(pad), 0});
}
void DSPKernel::stopAll() { stopRequested_.store(true); }
void DSPKernel::armLearn(bool armed) { learnedNote_.store(-1); learnArmed_.store(armed); }
int DSPKernel::takeLearnedNote() { return learnedNote_.exchange(-1); }
uint64_t DSPKernel::activeMask() const { return activeMask_.load(std::memory_order_relaxed); }

void DSPKernel::beginRender() {
    renderSequence_.fetch_add(1);
    if (stopRequested_.exchange(false)) {
        // Stop All annule aussi les déclenchements encore en file.
        commandTail_.store(commandHead_.load(std::memory_order_acquire), std::memory_order_release);
        releaseAll(kChokeSeconds);
    }
    uint32_t tail = commandTail_.load(std::memory_order_relaxed);
    const uint32_t head = commandHead_.load(std::memory_order_acquire);
    for (; tail != head; ++tail) {
        const Command c = commands_[tail % kCommandCapacity];
        if (c.type == 1) noteOn(c.pad, c.velocity); else noteOff(c.pad);
    }
    commandTail_.store(tail, std::memory_order_release);
}

void DSPKernel::endRender() {
    publishActivity();
    renderSequence_.fetch_add(1);
}

void DSPKernel::handleMIDI(uint8_t status, uint8_t data1, uint8_t data2) {
    const uint8_t type = status & 0xF0;
    const int d1 = data1 & 0x7F;
    const int d2 = data2 & 0x7F;

    if (type == 0xB0) {
        if (d1 == 120 || d1 == 123) releaseAll(kChokeSeconds);
        return;
    }
    if (type != 0x90 && type != 0x80) return;

    const bool on = type == 0x90 && d2 > 0;
    if (on && learnArmed_.exchange(false)) learnedNote_.store(d1);

    const int mapped = d1 - 12 * octaveOffset_.load(std::memory_order_relaxed);
    if (mapped < 0 || mapped > 127) return;
    const int pad = noteToPad_[mapped].load(std::memory_order_relaxed);
    if (pad < 0) return;
    if (on) noteOn(pad, d2); else noteOff(pad);
}

void DSPKernel::noteOn(int pad, int velocity) {
    const auto mode = static_cast<PlayMode>(pads_[pad].mode.load(std::memory_order_relaxed));
    const int group = pads_[pad].choke.load(std::memory_order_relaxed);

    if (mode == PlayMode::Loop) {
        bool wasPlaying = false;
        for (auto& v : voices_) {
            if (v.active && !v.releasing && v.pad == pad) {
                releaseVoice(v, kReleaseSeconds);
                wasPlaying = true;
            }
        }
        if (wasPlaying) return;
    }

    for (auto& v : voices_) {
        if (!v.active || v.releasing) continue;
        const bool sameGroup = group > 0 && pads_[v.pad].choke.load(std::memory_order_relaxed) == group;
        if (v.pad == pad || sameGroup) releaseVoice(v, kChokeSeconds);
    }
    startVoice(pad, velocity, mode);
}

void DSPKernel::noteOff(int pad) {
    if (static_cast<PlayMode>(pads_[pad].mode.load(std::memory_order_relaxed)) != PlayMode::Gate) return;
    for (auto& v : voices_) {
        if (v.active && !v.releasing && v.pad == pad) releaseVoice(v, kReleaseSeconds);
    }
}

void DSPKernel::startVoice(int pad, int velocity, PlayMode mode) {
    const Sample* s = pads_[pad].sample.load();
    if (s == nullptr) return;

    Voice* target = nullptr;
    for (auto& v : voices_) {
        if (!v.active) { target = &v; break; }
    }
    if (target == nullptr) { // vol de la voix la plus ancienne, en priorité une voix en release
        for (auto& v : voices_) {
            if (target == nullptr || (v.releasing && !target->releasing) ||
                (v.releasing == target->releasing && v.age < target->age)) target = &v;
        }
    }

    const double frames = static_cast<double>(s->left.size());
    *target = Voice{};
    target->active = true;
    target->looping = mode == PlayMode::Loop;
    target->pad = pad;
    target->sampleId = s->id;
    target->age = ++voiceClock_;
    target->position = std::min(std::floor(pads_[pad].trimStart.load() * frames), frames - 2.0);
    target->velocity = clampf(velocity / 127.0f, 0.0f, 1.0f);
}

void DSPKernel::releaseVoice(Voice& v, float seconds) {
    v.releasing = true;
    v.releaseStep = std::max(v.envelope, 0.001f) / static_cast<float>(seconds * hostSampleRate_);
}

void DSPKernel::releaseAll(float seconds) {
    for (auto& v : voices_) {
        if (v.active && !v.releasing) releaseVoice(v, seconds);
    }
}

void DSPKernel::render(float* outL, float* outR, int frames) {
    if (frames <= 0) return;
    std::memset(outL, 0, sizeof(float) * static_cast<size_t>(frames));
    std::memset(outR, 0, sizeof(float) * static_cast<size_t>(frames));
    const float master = masterGain_.load(std::memory_order_relaxed);
    for (auto& v : voices_) {
        if (v.active) renderVoice(v, outL, outR, frames, master);
    }
}

void DSPKernel::renderVoice(Voice& v, float* outL, float* outR, int frames, float master) {
    const Sample* s = pads_[v.pad].sample.load();
    if (s == nullptr || s->id != v.sampleId) { v.active = false; return; }

    const long total = static_cast<long>(s->left.size());
    const double start = std::min(std::floor(pads_[v.pad].trimStart.load() * static_cast<double>(total)),
                                  static_cast<double>(total - 2));
    const double end = std::max(std::floor(pads_[v.pad].trimEnd.load() * static_cast<double>(total)), start + 2.0);
    const double length = end - start;
    const double rate = s->sampleRate / hostSampleRate_;
    const double fade = std::max(1.0, std::min(kEdgeFadeSeconds * s->sampleRate, length * 0.5));
    const float attackStep = 1.0f / static_cast<float>(kAttackSeconds * hostSampleRate_);
    const float gain = pads_[v.pad].gain.load(std::memory_order_relaxed) * v.velocity * master;
    const float* left = s->left.data();
    const float* right = s->right.empty() ? left : s->right.data();

    if (v.position < start) v.position = start;

    for (int i = 0; i < frames; ++i) {
        if (v.position >= end) {
            if (!v.looping) { v.active = false; return; }
            v.position = start + std::fmod(v.position - start, length);
        }
        if (v.releasing) {
            v.envelope -= v.releaseStep;
            if (v.envelope <= 0.0f) { v.active = false; return; }
        } else if (v.envelope < 1.0f) {
            v.envelope = std::min(1.0f, v.envelope + attackStep);
        }
        double edge = std::min(1.0, (end - v.position) / fade);
        if (v.looping) edge = std::min(edge, (v.position - start) / fade);
        const float g = gain * v.envelope * static_cast<float>(edge);
        outL[i] += g * hermite(left, total, v.position);
        outR[i] += g * hermite(right, total, v.position);
        v.position += rate;
    }
}

void DSPKernel::publishActivity() {
    uint64_t mask = 0;
    for (const auto& v : voices_) {
        if (v.active && !v.releasing) mask |= (uint64_t{1} << v.pad);
    }
    activeMask_.store(mask, std::memory_order_relaxed);
}

} // namespace sax64
