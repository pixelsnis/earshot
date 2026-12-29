# Earshot

A menu bar app that finds an EQ for your headphones by ear, then keeps it on. macOS 15 or later.

Search for your headphones, play a song, and keep the side you like, up to eight times. Earshot starts from a published measurement of your headphones corrected towards a target, so every choice is already a sensible one.

- **Click** the menu bar icon to tune, edit and see the graph. **Right-click** to switch sounds.
- Each output remembers its own sound and switches by itself. Speakers are left alone.
- No music on? Play resumes your last player, like the keyboard's play key. If nothing resumes, it opens Spotify or Music.
- Hover a side to hold it. A small cursor shows this on the first pick, and leaves as soon as you do anything.
- Keys while picking: ← → keep a side, ↓ no difference, space switches sides, delete goes back.
- Keys afterwards: hold space for the original, delete undoes.
- The switch chooses what you hear: your picks or the target. Moving bars mark the one playing, and its arrow offers other targets. Your picks never change.
- The middle of every slider is the target. The output's name is a menu wherever it appears.
- Audio stays on the Mac. Earshot makes no network requests.

## Build

    ./build.sh          # Earshot.app, Apple silicon and Intel
    ./build.sh test     # also runs the sound checks

Needs Xcode 26 or later, for the icon. Then move `Earshot.app` to Applications.

## How it works

| File | |
|---|---|
| `src/AudioEngine.swift`, `src/dsp.c` | Captures system audio with a Core Audio process tap, filters it, plays it on the same output |
| `src/Player.swift` | Resumes your music when nothing is playing |
| `src/fit.c` | Fits four adjustable filters and up to three fixed ones from a measurement to a target |
| `src/EQ.swift` | A tuning, loudness matching and the eight picks |
| `src/Library.swift`, `data/` | 4,851 headphones and the targets that suit each measuring rig |
| `src/Profiles.swift`, `src/Tuner.swift` | Saved sounds, outputs and app state |
| `tools/make_data.py` | Rebuilds `data/` from AutoEq |

Measurements are only compared with targets made for the same kind of rig. On Brüel & Kjær 5128 measurements no official Harman target exists, so the app says "Harman style".

There is no equal-loudness (Fletcher-Munson) compensation on purpose: it needs the real level at your ears, and macOS cannot see an amplifier's volume knob.

## Licence

The code is under the [MIT licence](LICENSE). The headphone data in `data/` comes from other people: see [CREDITS.md](CREDITS.md).
