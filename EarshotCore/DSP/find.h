#pragma once
typedef struct Names Names;

/// Prepares names for searching. text holds count names, each ended by a newline, in lower or upper case. Letters outside
/// ASCII must already be lower case, and symbols outside ASCII must already be spaces.
Names *names_new(const char *text, int count);
void   names_free(Names *);

/// Finds the best matches, best first: the whole name, then its end, then the start of a word, then anywhere, then names
/// with every word somewhere. Shorter names win ties. whole is the search without spaces, words the same search with
/// single spaces, both in lower case with only letters, digits and +. Writes at most limit indices to best and returns how many.
int names_find(const Names *, const char *whole, const char *words, int *best, int limit);
