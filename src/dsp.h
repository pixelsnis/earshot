#pragma once
#include <CoreAudio/CoreAudio.h>
#include <stdbool.h>
#include "find.h"
#include "fit.h"
#define EQ_MAX 10

typedef struct { int n; float gain; double c[EQ_MAX][5]; } EQParams; // c = b0 b1 b2 a1 a2, normalised
typedef struct Engine Engine;

Engine *eng_new(void);
void  eng_reset(Engine *, double sampleRate, bool silent);           // only while IO is stopped
void  eng_set(Engine *, const EQParams *);                          // one writer thread; wait-free
void  eng_process(Engine *, const float *l, const float *r, int inStride,
                  float *outL, float *outR, int outStride, int frames);
float eng_take_peak(Engine *);                                      // input peak since last call
void  eng_copy_recent(Engine *, float *dst, int n);                 // newest n mono input samples
int   eng_layout(Engine *, char *dst, int cap);
#pragma clang assume_nonnull begin
OSStatus eng_ioproc(AudioObjectID, const AudioTimeStamp *, const AudioBufferList *, const AudioTimeStamp *,
                    AudioBufferList *, const AudioTimeStamp *, void * _Nullable);
#pragma clang assume_nonnull end
