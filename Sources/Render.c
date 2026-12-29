#include "Render.h"
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>

struct GainState {
    _Atomic float target;
    _Atomic int status;
    _Atomic UInt32 progress;
    float current;
};

static float limit(float x) { return isfinite(x) ? fminf(1, fmaxf(0, x)) : 0; }
GainState *GainCreate(float level) {
    GainState *state = calloc(1, sizeof(*state));
    if (state) {
        atomic_init(&state->target, limit(level));
        atomic_init(&state->status, 0);
        atomic_init(&state->progress, 0);
        state->current = limit(level);
    }
    return state;
}
void GainSet(GainState *s, float x) { atomic_store_explicit(&s->target, limit(x), memory_order_relaxed); }
UInt32 GainProgress(GainState *s) { return atomic_load_explicit(&s->progress, memory_order_relaxed); }
int GainStatus(GainState *s) { return atomic_load_explicit(&s->status, memory_order_relaxed); }
void GainFree(GainState *s) { free(s); }

// The validated aggregate supplies exactly one stereo tap and a float output.
// The render thread owns current. No dispatch, allocation, locks or Objective-C here.
OSStatus GainRender(AudioDeviceID device, const AudioTimeStamp *now, const AudioBufferList *in,
                    const AudioTimeStamp *it, AudioBufferList *out, const AudioTimeStamp *ot, void *ctx) {
    GainState *s = ctx;
    if (out) for (UInt32 i = 0; i < out->mNumberBuffers; ++i) {
        AudioBuffer b = out->mBuffers[i];
        if (b.mData) memset(b.mData, 0, b.mDataByteSize);
    }
    if (!out || !out->mNumberBuffers || !in || in->mNumberBuffers != 1) goto invalid;
    AudioBuffer src = in->mBuffers[0], dst = out->mBuffers[0];
    UInt32 channels = dst.mNumberChannels;
    if (!src.mData || !dst.mData || src.mNumberChannels != 2 || !channels) goto invalid;
    UInt32 frames = src.mDataByteSize / (2 * sizeof(float));
    UInt32 capacity = dst.mDataByteSize / sizeof(float) / channels;
    if (frames > capacity) frames = capacity;
    if (!frames) return noErr;
    const float *input = src.mData;
    float *output = dst.mData;
    float g = s->current, target = atomic_load_explicit(&s->target, memory_order_relaxed);
    UInt32 ramp = frames < 256 ? frames : 256;
    float step = (target - g) / ramp;
    if (target != 0 || g != 0) for (UInt32 f = 0; f < frames; ++f) {
        g = f + 1 >= ramp ? target : g + step;
        float l = input[f*2], r = input[f*2+1];
        if (channels == 1) output[f] = (l + r) * (0.5f * g);
        else { output[f*channels] = l*g; output[f*channels+1] = r*g; }
    }
    s->current = target;
    // Count valid buffers including digital silence. Only the render thread writes.
    atomic_store_explicit(&s->progress, GainProgress(s) + 1u, memory_order_relaxed);
    atomic_store_explicit(&s->status, 1, memory_order_relaxed);
    return noErr;
invalid:
    atomic_store_explicit(&s->status, -1, memory_order_relaxed);
    return noErr;
}
