#include "fit.h"
#include <Accelerate/Accelerate.h>
#include <math.h>
#include <stdbool.h>
#include <string.h>

#define MAXN 512
#define MAXF 12
#define FS 48000.0

static void coefficients(const FitFilter *f, double fs, double k[5]) {
    double A = pow(10, f->gain / 40), w = 2 * M_PI * fmin(f->freq, fs * 0.45) / fs, c = cos(w), al = sin(w) / (2 * f->q), b[3], a[3];
    if (f->kind == 0) {
        b[0] = 1 + al * A; b[1] = -2 * c; b[2] = 1 - al * A; a[0] = 1 + al / A; a[1] = -2 * c; a[2] = 1 - al / A;
    } else if (f->kind == 3) {
        b[0] = b[2] = (1 + c) / 2; b[1] = -(1 + c); a[0] = 1 + al; a[1] = -2 * c; a[2] = 1 - al;
    } else {
        double s = 2 * sqrt(A) * al;
        if (f->kind == 2) c = -c;                           // a high shelf is a low shelf mirrored around a quarter of the sample rate
        b[0] = A * (A + 1 - (A - 1) * c + s); b[1] = 2 * A * (A - 1 - (A + 1) * c); b[2] = A * (A + 1 - (A - 1) * c - s);
        a[0] = A + 1 + (A - 1) * c + s; a[1] = -2 * (A - 1 + (A + 1) * c); a[2] = A + 1 + (A - 1) * c - s;
        if (f->kind == 2) { b[1] = -b[1]; a[1] = -a[1]; }
    }
    k[0] = b[0] / a[0]; k[1] = b[1] / a[0]; k[2] = b[2] / a[0]; k[3] = a[1] / a[0]; k[4] = a[2] / a[0];
}

/// What a response needs to know about each frequency: sin(w / 2) squared. Working it out once is most of the speed.
static void warp(const double *freqs, int n, double fs, double *phi) {
    for (int i = 0; i < n; i++) { double s = sin(M_PI * freqs[i] / fs); phi[i] = s * s; }
}

/// Adds the filters' response in dB at n <= MAXN warped frequencies. |x + y/z + v/z^2|^2 written in phi needs no more
/// trigonometry, and stays exact in the deep bass.
static void respond(const FitFilter *f, int count, const double *restrict phi, int n, double fs, double *restrict out) {
    for (int j = 0; j < count; j++) {
        double k[5], ratio[MAXN]; coefficients(&f[j], fs, k);
        double b0 = k[0] + k[1] + k[2], b1 = -4 * (k[0] * k[1] + 4 * k[0] * k[2] + k[1] * k[2]), b2 = 16 * k[0] * k[2];
        double a0 = 1 + k[3] + k[4], a1 = -4 * (k[3] + 4 * k[4] + k[3] * k[4]), a2 = 16 * k[4];
        b0 *= b0; a0 *= a0;
        for (int i = 0; i < n; i++) ratio[i] = (b0 + phi[i] * (b1 + phi[i] * b2)) / (a0 + phi[i] * (a1 + phi[i] * a2));
        vvlog10(ratio, ratio, &n);
        for (int i = 0; i < n; i++) out[i] += 10 * ratio[i];
    }
}

void fit_response(const FitFilter *f, int count, const double *freqs, int n, double fs, double *out) {
    for (int at = 0; at < n; at += MAXN) {
        double phi[MAXN]; int m = n - at < MAXN ? n - at : MAXN;
        warp(freqs + at, m, fs, phi); respond(f, count, phi, m, fs, out + at);
    }
}

typedef struct { int n; double phi[MAXN], want[MAXN], w[MAXN], lo[4], hi[4]; } Job;

/// Best gains for fixed frequencies and widths, with a free overall level. Returns the weighted RMS error; r = what is left.
static double gains(const Job *t, FitFilter *f, int count, int rounds, double *r) {
    static const double peakLo = -10, peakHi = 4.5;
    int m = count + 1;
    double err = 0;
    for (int round = 0; round <= rounds; round++) {
        double have[MAXN] = { 0 }, level = 0, sw = 0;
        respond(f, count, t->phi, t->n, FS, have);
        for (int i = 0; i < t->n; i++) { r[i] = t->want[i] - have[i]; level += t->w[i] * r[i]; sw += t->w[i]; }
        level /= sw; err = 0;
        for (int i = 0; i < t->n; i++) { r[i] -= level; err += t->w[i] * r[i] * r[i]; }
        err = sqrt(err / sw);
        if (round == rounds) break;
        double J[MAXF + 1][MAXN], A[MAXF + 1][MAXF + 2];
        for (int j = 0; j < count; j++) {
            FitFilter up = f[j], dn = f[j]; up.gain += 0.5; dn.gain -= 0.5;
            double a[MAXN] = { 0 }, b[MAXN] = { 0 };
            respond(&up, 1, t->phi, t->n, FS, a); respond(&dn, 1, t->phi, t->n, FS, b);
            for (int i = 0; i < t->n; i++) J[j][i] = a[i] - b[i];
        }
        for (int i = 0; i < t->n; i++) J[count][i] = 1;
        for (int p = 0; p < m; p++) {
            for (int q = 0; q < m; q++) { A[p][q] = 0; for (int i = 0; i < t->n; i++) A[p][q] += t->w[i] * J[p][i] * J[q][i]; }
            A[p][m] = 0; for (int i = 0; i < t->n; i++) A[p][m] += t->w[i] * J[p][i] * r[i];
            if (p < count) { A[p][p] += 0.004 * sw; A[p][m] -= 0.004 * sw * f[p].gain; }  // prefer small gains when filters overlap
        }
        for (int p = 0; p < m; p++) {                       // Gauss-Jordan; the system is positive definite
            double d = A[p][p]; for (int q = p; q <= m; q++) A[p][q] /= d;
            for (int o = 0; o < m; o++) if (o != p) { double k = A[o][p]; for (int q = p; q <= m; q++) A[o][q] -= k * A[p][q]; }
        }
        for (int j = 0; j < count; j++) f[j].gain = fmin(fmax(f[j].gain + A[j][m], j < 4 ? t->lo[j] : peakLo), j < 4 ? t->hi[j] : peakHi);
    }
    return err;
}

int fit_tuning(const double *x, const double *diff, int n, FitFilter *f, const double lo[4], const double hi[4], int maxPeaks, double *error) {
    if (n > MAXN) n = MAXN;
    if (maxPeaks > MAXF - 4) maxPeaks = MAXF - 4;
    Job t = { .n = n }; warp(x, n, FS, t.phi);
    memcpy(t.lo, lo, sizeof t.lo); memcpy(t.hi, hi, sizeof t.hi);
    for (int i = 0; i < n; i++) {
        // Treble detail differs from ear to ear, so it is smoothed and counts less. Open headphones cannot make deep bass, so chasing it only costs headroom.
        double half = x[i] < 3000 ? 0.08 : 0.08 + 0.25 * fmin(1, log2(x[i] / 3000) / 1.4), sum = 0; int c = 0;
        for (int j = 0; j < n; j++) if (fabs(log2(x[j] / x[i])) <= half) { sum += diff[j]; c++; }
        // Two labs measuring the same headphone disagree by 2 dB or more up there, and too much treble hurts, so boosts stay small.
        double most = x[i] < 4000 ? 8 : 8 - 6 * fmin(1, log2(x[i] / 4000) / log2(6500.0 / 4000));
        t.want[i] = fmin(fmax(sum / c, -12), most);
        t.w[i] = x[i] < 30 ? 0.1 : x[i] < 45 ? 0.45 : x[i] < 6500 ? 1 : fmax(0.05, 1 - log2(x[i] / 6500));
    }
    double r[MAXN];
    int count = 4;
    for (int j = 0; j < 4; j++) f[j].gain = 0;
    double err = gains(&t, f, count, 4, r);
    while (count < 4 + maxPeaks) {
        FitFilter best = { 0, 1000, 0, 1 }; double score = 0;
        for (double c = 140; c < 9000; c *= 1.1225) for (int k = 0; k < 4; k++) {
            FitFilter u = { 0, c, 1, (double[]){ 0.8, 1.4, 2.2, 3.2 }[k] };
            double b[MAXN] = { 0 }, rb = 0, bb = 0; respond(&u, 1, t.phi, n, FS, b);
            for (int i = 0; i < n; i++) { rb += t.w[i] * r[i] * b[i]; bb += t.w[i] * b[i] * b[i]; }
            if (rb * rb / bb > score) { score = rb * rb / bb; best = u; best.gain = rb / bb; }
        }
        FitFilter next[MAXF]; memcpy(next, f, sizeof(FitFilter) * count); next[count] = best;
        double s[MAXN], e = gains(&t, next, count + 1, 3, s);
        for (double step = 1.12; step > 1.02; step = sqrt(step)) for (int j = 4; j <= count; j++) for (int k = 0; k < 4; k++) {
            FitFilter try[MAXF]; memcpy(try, next, sizeof(FitFilter) * (count + 1));
            if (k < 2) try[j].freq *= k ? step : 1 / step; else try[j].q *= k == 3 ? step * step : 1 / (step * step);
            if (try[j].freq < 130 || try[j].freq > 9500 || try[j].q < 0.6 || try[j].q > 3.5) continue;
            double v[MAXN], e2 = gains(&t, try, count + 1, 2, v);
            if (e2 < e - 1e-4) { e = e2; memcpy(next, try, sizeof(FitFilter) * (count + 1)); memcpy(s, v, sizeof(double) * n); }
        }
        if (err - e < 0.06) break;                          // not worth another filter
        err = e; count++; memcpy(f, next, sizeof(FitFilter) * count); memcpy(r, s, sizeof(double) * n);
    }
    // Lowest first, so the settings read from bass to treble.
    for (int a = 4; a < count; a++) for (int b = a + 1; b < count; b++) if (f[b].freq < f[a].freq) { FitFilter z = f[a]; f[a] = f[b]; f[b] = z; }
    if (error) *error = err;
    return count;
}
