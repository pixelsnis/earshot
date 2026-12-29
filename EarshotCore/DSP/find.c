#include "find.h"
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>

// Every name keeps only its letters, digits and +, in one block of memory, so a search reads straight through it.
typedef struct { int at, length; } Name;            // where its key is, and how many characters the full name has
struct Names { int count; Name *names; char *keys; bool *starts; };   // starts: a word begins here

static bool plain(unsigned char c) { return (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c >= 0x80; }

Names *names_new(const char *text, int count) {
    size_t size = strlen(text) + 1;                 // a key is never longer than its name, and the newline leaves room for its end
    Names *n = malloc(sizeof *n);
    *n = (Names){ count, calloc(count, sizeof(Name)), calloc(size, 1), calloc(size, sizeof(bool)) };
    int at = 0;
    for (int i = 0; i < count; i++) {
        n->names[i].at = at;
        bool inside = false;
        for (; *text && *text != '\n'; text++) {
            unsigned char c = *text; if (c >= 'A' && c <= 'Z') c += 'a' - 'A';
            if ((c & 0xC0) != 0x80) n->names[i].length++;
            if (plain(c)) { n->starts[at] = !inside; inside = true; n->keys[at++] = c; }
            else { inside = false; if (c == '+') n->keys[at++] = c; }
        }
        if (*text) text++;
        n->keys[at++] = 0;
    }
    return n;
}

void names_free(Names *n) { if (n) { free(n->names); free(n->keys); free(n->starts); free(n); } }

/// 0 = the whole name, 1 = its end, 2 = the start of a word, 3 = anywhere. "hd 600" is the HD 600 before it is the AH-D600.
static int closeness(const char *key, const bool *starts, const char *whole) {
    if (!strcmp(key, whole)) return 0;
    int best = 3;
    for (int s = 0; key[s]; s++) if (starts[s]) {
        const char *k = key + s, *w = whole;
        while (*k && *w && (*k == '+' || *k == *w)) { if (*k != '+') w++; k++; }    // a + between words does not separate them
        if (*w) continue;
        while (*k == '+') k++;
        if (!*k) return 1;
        best = 2;
    }
    return best;
}

int names_find(const Names *n, const char *whole, const char *words, int *best, int limit) {
    if (limit <= 0 || !*whole) return 0;
    char *each = strdup(words);
    int parts = 1, found = 0;
    for (char *c = each; *c; c++) if (*c == ' ') { *c = 0; parts++; }
    int *rank = malloc(limit * sizeof *rank);
    for (int i = 0; i < n->count; i++) {
        const Name *name = &n->names[i]; const char *key = n->keys + name->at;
        int r = 4;
        if (strstr(key, whole)) r = closeness(key, n->starts + name->at, whole);
        else {
            const char *w = each; int p = 0;
            for (; p < parts && strstr(key, w); p++) w += strlen(w) + 1;
            if (p < parts) continue;
        }
        int to = found;                             // keep the best few in order; earlier names win ties
        while (to > 0 && (r < rank[to - 1] || (r == rank[to - 1] && name->length < n->names[best[to - 1]].length))) to--;
        if (to == limit) continue;
        if (found < limit) found++;
        for (int j = found - 1; j > to; j--) { best[j] = best[j - 1]; rank[j] = rank[j - 1]; }
        best[to] = i; rank[to] = r;
    }
    free(each); free(rank);
    return found;
}
