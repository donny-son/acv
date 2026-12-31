// Feed 48 kHz signed mono PCM to Core Audio. Never wait on the real-time thread.
// Flush queued speech when the stream stops, stalls or changes clients.
#include <stdatomic.h>
#include "../ACVProducer.h"
#define ACV_PCM 'acvp'
static pthread_mutex_t micLock = PTHREAD_MUTEX_INITIALIZER;
static int16_t samples[8192];
static size_t first, available;
static uint64_t lastWrite;
static _Atomic float micGain = 1;
static _Atomic bool micMuted = false;

static OSStatus micWrite(CFDataRef data) {
    if (!data || CFGetTypeID(data) != CFDataGetTypeID()) return kAudioHardwareIllegalOperationError;
    CFIndex bytes = CFDataGetLength(data);
    if (bytes > sizeof(samples) || bytes % 2) return kAudioHardwareBadPropertySizeError;
    pthread_mutex_lock(&micLock);
    size_t frames = bytes / 2;
    if (!frames || available + frames > 8192) available = 0;
    const UInt8 *src = CFDataGetBytePtr(data);
    for (size_t i = 0; i < frames; ++i)
        memcpy(&samples[(first + available + i) % 8192], src + i*2, 2);
    available += frames;
    lastWrite = mach_absolute_time();
    pthread_mutex_unlock(&micLock);
    return 0;
}

static void micRead(float *out, UInt32 frames) {
    memset(out, 0, frames * 2 * sizeof(float));
    if (pthread_mutex_trylock(&micLock)) return;
    if (mach_absolute_time() - lastWrite > 9600 * gDevice_HostTicksPerFrame) available = 0;
    float gain = micMuted ? 0 : micGain / 32768.f;
    for (UInt32 i = 0; i < frames && available; i++) {
        out[2*i] = out[2*i+1] = samples[first] * gain;
        first = (first + 1) % 8192;
        available--;
    }
    pthread_mutex_unlock(&micLock);
}
