#pragma once
#include <CoreAudio/CoreAudio.h>
typedef struct GainState GainState;
GainState *GainCreate(float level);
void GainSet(GainState *, float level);
void GainFree(GainState *);
UInt32 GainProgress(GainState *);
UInt32 GainIrregular(GainState *);
UInt32 GainDiscontinuities(GainState *);
int GainStatus(GainState *);
OSStatus GainRender(AudioDeviceID, const AudioTimeStamp *, const AudioBufferList *,
                    const AudioTimeStamp *, AudioBufferList *, const AudioTimeStamp *, void *);
static inline OSStatus GainAttach(AudioDeviceID device, GainState *state, AudioDeviceIOProcID *proc) {
    return AudioDeviceCreateIOProcID(device, GainRender, state, proc);
}
