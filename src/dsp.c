#include "dsp.h"
#include <math.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define RING 8192
#define DIRTY 4

typedef struct { EQParams p; double z[2][EQ_MAX][2]; } Chain;

struct Engine {
    Chain chain[2];
    int cur;                  // audible chain
    int fade, fadeLen;        // fade > 0: crossfading towards chain[!cur]
    EQParams box[3];          // triple buffer: UI thread -> audio thread
    int back, front;
    atomic_int mid;
    float limiter, release;
    bool silent;
    float ring[RING];
    atomic_uint head;
    _Atomic float peak;
    atomic_int nIn, nOut, inCh, outCh, frames;
};

Engine *eng_new(void) {
    Engine *e = calloc(1, sizeof *e);
    for (int i = 0; i < 3; i++) e->box[i].gain = 1;
    e->back = 0; e->front = 1; atomic_store(&e->mid, 2);
    eng_reset(e, 48000, false);
    return e;
}

void eng_reset(Engine *e, double sr, bool silent) {
    memset(e->chain[0].z, 0, sizeof e->chain[0].z);
    memset(e->chain[1].z, 0, sizeof e->chain[1].z);
    e->chain[0].p.gain = e->chain[0].p.gain ? e->chain[0].p.gain : 1;
    e->chain[1].p.gain = e->chain[1].p.gain ? e->chain[1].p.gain : 1;
    e->fade = 0; e->fadeLen = (int)(sr * 0.03);
    e->limiter = 1; e->release = (float)(1 - exp(-1 / (sr * 0.12)));
    e->silent = silent;
    atomic_store(&e->peak, 0);
}

void eng_set(Engine *e, const EQParams *p) {
    e->box[e->back] = *p;
    e->back = atomic_exchange(&e->mid, e->back | DIRTY) & 3;
}

static inline double run(Chain *k, int ch, double x) {
    for (int i = 0; i < k->p.n; i++) {
        const double *c = k->p.c[i]; double *z = k->z[ch][i];
        double y = c[0] * x + z[0];
        z[0] = c[1] * x - c[3] * y + z[1];
        z[1] = c[2] * x - c[4] * y;
        x = y;
    }
    return x * k->p.gain;
}

void eng_process(Engine *e, const float *l, const float *r, int is, float *oL, float *oR, int os, int frames) {
    unsigned h = atomic_load_explicit(&e->head, memory_order_relaxed);
    float pk = 0;
    for (int i = 0; i < frames; i++) {
        if (!e->fade && (atomic_load_explicit(&e->mid, memory_order_relaxed) & DIRTY)) {
            e->front = atomic_exchange(&e->mid, e->front) & 3;
            Chain *next = &e->chain[!e->cur];
            *next = e->chain[e->cur];             // start from the live filter state, so no click
            next->p = e->box[e->front];
            e->fade = e->fadeLen;
        }
        double x[2] = { l[i * is], r[i * is] }, y[2];
        float a = fmaxf(fabsf((float)x[0]), fabsf((float)x[1]));
        if (a > pk) pk = a;
        e->ring[h++ & (RING - 1)] = 0.5f * (float)(x[0] + x[1]);  // before the EQ, so the bars can't hint at A or B
        for (int c = 0; c < 2; c++) y[c] = run(&e->chain[e->cur], c, x[c]);
        if (e->fade) {
            double t = 1 - (double)e->fade / e->fadeLen; t = t * t * (3 - 2 * t);
            for (int c = 0; c < 2; c++) y[c] += t * (run(&e->chain[!e->cur], c, x[c]) - y[c]);
            if (--e->fade == 0) e->cur = !e->cur;
        }
        // Safety limiter. Trims already leave headroom, so this rarely acts.
        double m = fmax(fabs(y[0]), fabs(y[1]));
        e->limiter += (1 - e->limiter) * e->release;
        if (m * e->limiter > 0.985) e->limiter = (float)(0.985 / m);
        float fl = (float)(y[0] * e->limiter), fr = (float)(y[1] * e->limiter);
        if (oL) oL[i * os] = e->silent ? 0 : fl;
        if (oR) oR[i * os] = e->silent ? 0 : fr;
    }
    for (int k = 0; k < 2; k++) for (int c = 0; c < 2; c++) for (int i = 0; i < EQ_MAX; i++) for (int j = 0; j < 2; j++)
        if (fabs(e->chain[k].z[c][i][j]) < 1e-25) e->chain[k].z[c][i][j] = 0;
    atomic_store_explicit(&e->head, h, memory_order_release);
    if (pk > atomic_load(&e->peak)) atomic_store(&e->peak, pk);
}

float eng_take_peak(Engine *e) { return atomic_exchange(&e->peak, 0); }

void eng_copy_recent(Engine *e, float *dst, int n) {
    unsigned h = atomic_load_explicit(&e->head, memory_order_acquire);
    for (int i = 0; i < n; i++) dst[i] = e->ring[(h - n + i) & (RING - 1)];
}

int eng_layout(Engine *e, char *dst, int cap) {
    return snprintf(dst, cap, "in: %d buffers, tap %d ch | out: %d buffers, %d ch | %d frames",
        atomic_load(&e->nIn), atomic_load(&e->inCh), atomic_load(&e->nOut), atomic_load(&e->outCh), atomic_load(&e->frames));
}

OSStatus eng_ioproc(AudioObjectID dev, const AudioTimeStamp *now, const AudioBufferList *in, const AudioTimeStamp *inT,
                    AudioBufferList *out, const AudioTimeStamp *outT, void *ctx) {
    Engine *e = ctx;
    for (UInt32 b = 0; b < out->mNumberBuffers; b++)
        if (out->mBuffers[b].mData) memset(out->mBuffers[b].mData, 0, out->mBuffers[b].mDataByteSize);
    if (!in || !in->mNumberBuffers) return noErr;
    // The interface's own microphone streams come first in the aggregate. The tap is always last.
    const AudioBuffer *t = &in->mBuffers[in->mNumberBuffers - 1];
    if (!t->mData || !t->mNumberChannels) return noErr;
    int ich = t->mNumberChannels, frames = t->mDataByteSize / (sizeof(float) * ich);
    float *o[2] = { 0, 0 }; int os[2] = { 1, 1 }, found = 0, total = 0;
    for (UInt32 b = 0; b < out->mNumberBuffers; b++) {
        AudioBuffer *B = &out->mBuffers[b]; total += B->mNumberChannels;
        if (!B->mData || !B->mNumberChannels) continue;
        int f = B->mDataByteSize / (sizeof(float) * B->mNumberChannels); if (f < frames) frames = f;
        for (UInt32 c = 0; c < B->mNumberChannels && found < 2; c++, found++) { o[found] = (float *)B->mData + c; os[found] = B->mNumberChannels; }
    }
    atomic_store(&e->nIn, in->mNumberBuffers); atomic_store(&e->nOut, out->mNumberBuffers);
    atomic_store(&e->inCh, ich); atomic_store(&e->outCh, total); atomic_store(&e->frames, frames);
    const float *s = t->mData;
    if (os[0] == os[1] || !o[1]) eng_process(e, s, s + (ich > 1), ich, o[0], o[1], os[0], frames);
    return noErr;
}
