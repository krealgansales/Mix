#include "Render.h"
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>

// At most 5.34 ms at 48 kHz, with no added latency on matched streams.
enum { CarryFrames = 256 };
struct GainState {
    _Atomic float target;
    _Atomic int status;
    _Atomic UInt32 progress;
    _Atomic UInt32 irregular;
    _Atomic UInt32 discontinuities;
    float current;
    UInt32 saved, channels;
    double nextTime;
    int hasTime;
    float carry[CarryFrames * 2];
};

static float limit(float x) { return isfinite(x) ? fminf(1, fmaxf(0, x)) : 0; }
GainState *GainCreate(float level) {
    GainState *state = calloc(1, sizeof(*state));
    if (state) {
        atomic_init(&state->target, limit(level));
        atomic_init(&state->status, 0);
        atomic_init(&state->progress, 0);
        atomic_init(&state->irregular, 0);
        atomic_init(&state->discontinuities, 0);
        state->current = limit(level);
    }
    return state;
}
void GainSet(GainState *s, float x) { atomic_store_explicit(&s->target, limit(x), memory_order_relaxed); }
UInt32 GainProgress(GainState *s) { return atomic_load_explicit(&s->progress, memory_order_relaxed); }
UInt32 GainIrregular(GainState *s) { return atomic_load_explicit(&s->irregular, memory_order_relaxed); }
UInt32 GainDiscontinuities(GainState *s) { return atomic_load_explicit(&s->discontinuities, memory_order_relaxed); }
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
    UInt32 count = src.mDataByteSize / (2 * sizeof(float));
    UInt32 capacity = dst.mDataByteSize / sizeof(float) / channels;
    if (!count || !capacity || src.mDataByteSize % (2 * sizeof(float)) ||
        dst.mDataByteSize % sizeof(float) || (dst.mDataByteSize / sizeof(float)) % channels) goto invalid;
    if (count != capacity)
        atomic_store_explicit(&s->irregular, GainIrregular(s)+1u, memory_order_relaxed);
    int timed = ot && (ot->mFlags & kAudioTimeStampSampleTimeValid);
    if (timed && s->hasTime && fabs(ot->mSampleTime - s->nextTime) > 0.5) {
        s->saved = 0;
        atomic_store_explicit(&s->discontinuities, GainDiscontinuities(s)+1u, memory_order_relaxed);
    }
    s->hasTime = timed;
    if (timed) s->nextTime = ot->mSampleTime + capacity;
    if (channels != s->channels) s->saved = 0;
    s->channels = channels;
    UInt32 available = count + s->saved;
    UInt32 frames = available > capacity ? capacity : available;
    const float *input = src.mData;
    float *output = dst.mData;
    float g = s->current, target = atomic_load_explicit(&s->target, memory_order_relaxed);
    UInt32 ramp = frames < 256 ? frames : 256;
    float step = (target - g) / ramp;
    if (target != 0 || g != 0) for (UInt32 f = 0; f < frames; ++f) {
        g = f + 1 >= ramp ? target : g + step;
        const float *pair = f < s->saved ? s->carry + f*2 : input + (f-s->saved)*2;
        float l = pair[0], r = pair[1];
        if (channels == 1) output[f] = (l + r) * (0.5f * g);
        else { output[f*channels] = l*g; output[f*channels+1] = r*g; }
    }
    // Preserve surplus stereo frames in order across uneven callback sizes.
    // Never replay samples from a muted or disconnected stream.
    UInt32 left = available - frames;
    if (target == 0) left = 0;
    if (left > CarryFrames) left = CarryFrames;
    if (left) {
        UInt32 old = frames < s->saved ? s->saved - frames : 0;
        if (old) memmove(s->carry, s->carry + frames*2, old*2*sizeof(float));
        UInt32 consumed = frames > s->saved ? frames - s->saved : 0;
        memcpy(s->carry + old*2, input + consumed*2, (left-old)*2*sizeof(float));
    }
    s->saved = left;
    s->current = target;
    // Count valid buffers including digital silence. Only the render thread writes.
    atomic_store_explicit(&s->progress, GainProgress(s) + 1u, memory_order_relaxed);
    atomic_store_explicit(&s->status, 1, memory_order_relaxed);
    return noErr;
invalid:
    s->saved = 0;
    s->hasTime = 0;
    atomic_store_explicit(&s->irregular, GainIrregular(s)+1u, memory_order_relaxed);
    atomic_store_explicit(&s->status, -1, memory_order_relaxed);
    return noErr;
}
