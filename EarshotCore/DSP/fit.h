#pragma once
// One filter: kind 0 = peak, 1 = low shelf, 2 = high shelf, 3 = high pass (RBJ cookbook).
typedef struct { int kind; double freq, gain, q; } FitFilter;

/// Adds the response of these filters, in dB, at n frequencies to out.
void fit_response(const FitFilter *f, int count, const double *freqs, int n, double fs, double *out);

/// Finds the gains of the four adjustable filters and up to maxPeaks extra ones that best turn the headphone into the
/// target. f holds the four on entry and everything on return. diff = target - headphone, in dB. Returns the filter
/// count; *error is the remaining weighted RMS error in dB.
int fit_tuning(const double *freqs, const double *diff, int n, FitFilter *f, const double lo[4], const double hi[4], int maxPeaks, double *error);
