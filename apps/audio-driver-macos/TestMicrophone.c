// Run in process, without touching coreaudiod or the hardware microphone.
#define ACV_MICROPHONE 1
#include "MonitorOSAudio.c"
#include <assert.h>

int main(void) {
    AudioServerPlugInDriverRef driver = gAudioServerPlugInDriverRef;
    AudioObjectPropertyAddress address = {kAudioDevicePropertyStreams,kAudioObjectPropertyScopeInput,0};
    UInt32 size, changed;
    assert(!MonitorOSAudio_GetDevicePropertyDataSize(driver, kObjectID_Device, 0, &address, 0, NULL, &size));
    assert(size == sizeof(AudioObjectID));
    address.mScope = kAudioObjectPropertyScopeOutput;
    assert(!MonitorOSAudio_GetDevicePropertyDataSize(driver, kObjectID_Device, 0, &address, 0, NULL, &size));
    assert(!size);
    address.mScope = kAudioObjectPropertyScopeGlobal;
    address.mSelector = ACV_PCM;
    assert(MonitorOSAudio_HasDeviceProperty(driver, kObjectID_Device, 0, &address));
    int16_t pcm[] = {16384, -32768};
    CFDataRef data = CFDataCreate(NULL, (UInt8*)pcm, sizeof(pcm));
    gDevice_HostTicksPerFrame = 100000;
    assert(MonitorOSAudio_SetDevicePropertyData(driver, kObjectID_Device, 0, &address, 0, NULL,
                                              sizeof(data), &data, &changed, NULL) == kAudioHardwareIllegalOperationError);
    assert(!ACVIsProducer(getpid()));
    assert(!micWrite(data));
    float stereo[6] = {0,0,0,0,1,1};
    assert(!MonitorOSAudio_DoIOOperation(driver, kObjectID_Device, kObjectID_Stream_Output, 0,
        kAudioServerPlugInIOOperationReadInput, 3, NULL, stereo, NULL));
    assert(stereo[0] == 0.5 && stereo[1] == 0.5 && stereo[2] == -1 && stereo[3] == -1);
    assert(stereo[4] == 0 && stereo[5] == 0);
    assert(!micWrite(data));
    micMuted = true;
    micRead(stereo, 2);
    assert(!stereo[0] && !stereo[1] && !stereo[2] && !stereo[3]);
    CFRelease(data);
    data = CFDataCreate(NULL, (UInt8*)pcm, 3);
    assert(micWrite(data) == kAudioHardwareBadPropertySizeError);
    CFRelease(data);
    return 0;
}
