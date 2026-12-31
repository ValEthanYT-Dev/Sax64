// Tests du moteur, sans Xcode :
//   g++ -std=c++17 -O1 -pthread -IAUv3/DSP Tests/dsp_test.cpp AUv3/DSP/DSPKernel.cpp -o /tmp/dsp_test && /tmp/dsp_test
#include "DSPKernel.hpp"

#include <atomic>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <new>
#include <thread>
#include <vector>

static thread_local bool gAudioSection = false;
static std::atomic<int> gAudioAllocations{0};

void* operator new(std::size_t n) {
    if (gAudioSection) gAudioAllocations++;
    if (void* p = std::malloc(n ? n : 1)) return p;
    throw std::bad_alloc();
}
void operator delete(void* p) noexcept { std::free(p); }
void operator delete(void* p, std::size_t) noexcept { std::free(p); }

using namespace sax64;

static int gFailures = 0;
#define CHECK(cond) do { if (!(cond)) { std::printf("ECHEC ligne %d : %s\n", __LINE__, #cond); gFailures++; } } while (0)

static float block(DSPKernel& k, int frames = 512, int status = 0, int d1 = 0, int d2 = 0) {
    static float l[4096], r[4096];
    gAudioSection = true;
    k.beginRender();
    if (status) k.handleMIDI((uint8_t)status, (uint8_t)d1, (uint8_t)d2);
    k.render(l, r, frames);
    k.endRender();
    gAudioSection = false;
    float peak = 0;
    for (int i = 0; i < frames; i++) {
        CHECK(std::isfinite(l[i]) && std::isfinite(r[i]));
        peak = std::fmax(peak, std::fabs(l[i]));
    }
    return peak;
}
static bool playing(DSPKernel& k, int pad) { return (k.activeMask() >> pad) & 1; }

int main() {
    DSPKernel k;
    k.prepare(48000);
    std::vector<float> one(4800, 0.5f); // 100 ms
    for (int p = 0; p < kPadCount; p++) {
        k.setSample(p, one.data(), nullptr, one.size(), 48000);
        k.setNoteMapping(36 + p, p);
        k.setPadParams(p, PlayMode::OneShot, 0, 1, 0, 1);
    }
    k.setMasterGain(1);

    // One-shot : ignore le note off, s'arrête à la fin
    CHECK(block(k, 512, 0x90, 36, 127) > 0.45f);
    block(k, 512, 0x80, 36, 0);
    CHECK(playing(k, 0));
    for (int i = 0; i < 12; i++) block(k);
    CHECK(!playing(k, 0));
    CHECK(block(k) == 0.0f);

    // Gate : s'arrête au note off (vélocité 0 comprise)
    k.setPadParams(1, PlayMode::Gate, 0, 1, 0, 1);
    block(k, 512, 0x90, 37, 100);
    CHECK(playing(k, 1));
    block(k, 2048, 0x90, 37, 0);
    CHECK(!playing(k, 1));

    // Loop : 2e appui = arrêt
    k.setPadParams(2, PlayMode::Loop, 0, 1, 0, 1);
    block(k, 512, 0x90, 38, 127);
    for (int i = 0; i < 40; i++) block(k);
    CHECK(playing(k, 2));
    block(k, 2048, 0x90, 38, 127);
    CHECK(!playing(k, 2));
    CHECK(block(k) == 0.0f);

    // Choke group
    k.setPadParams(3, PlayMode::Loop, 1, 1, 0, 1);
    k.setPadParams(4, PlayMode::Loop, 1, 1, 0, 1);
    block(k, 512, 0x90, 39, 127);
    block(k, 512, 0x90, 40, 127);
    CHECK(!playing(k, 3) && playing(k, 4));

    // Stop All
    k.stopAll();
    block(k, 2048);
    CHECK(k.activeMask() == 0);

    // Polyphonie 64 pads
    for (int p = 0; p < kPadCount; p++) k.setPadParams(p, PlayMode::Loop, 0, 1, 0, 1);
    for (int p = 0; p < kPadCount; p++) k.trigger(p, 127);
    block(k);
    CHECK(k.activeMask() == ~uint64_t{0});
    k.stopAll();
    block(k, 2048);

    // Octave + MIDI Learn
    k.setOctaveOffset(1);
    k.armLearn(true);
    block(k, 512, 0x90, 48, 127);
    CHECK(k.takeLearnedNote() == 48);
    CHECK(k.takeLearnedNote() == -1);
    CHECK(playing(k, 0));
    k.setOctaveOffset(0);
    k.stopAll();
    block(k, 2048);

    // Remplacement d'un sample en cours de lecture
    k.trigger(5, 127);
    block(k);
    k.setSample(5, one.data(), one.data(), one.size(), 44100);
    block(k);
    CHECK(!playing(k, 5));

    CHECK(gAudioAllocations.load() == 0);

    // Stress : remplacement de samples pendant le rendu (à lancer avec -fsanitize=thread/address)
    std::atomic<bool> run{true};
    std::thread audio([&] {
        int i = 0;
        while (run) { block(k, 128, 0x90, 36 + (i++ % 8), 127); }
    });
    for (int i = 0; i < 3000; i++) {
        k.setSample(i % 8, one.data(), nullptr, 2 + (i % 4000), 48000);
        if (i % 7 == 0) k.clearSample((i + 3) % 8);
    }
    run = false;
    audio.join();
    k.collectGarbage();

    std::printf(gFailures ? "%d échec(s)\n" : "Tous les tests passent (%d échec)\n", gFailures);
    return gFailures ? 1 : 0;
}
