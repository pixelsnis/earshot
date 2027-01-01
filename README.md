<div align="center">

<img src="docs/icon.png" width="160" alt="Earshot app icon">

# Earshot

Tune your headphones by ear from the Mac menu bar. Free and open source.

[![Latest release](https://img.shields.io/github/v/release/pixelsnis/earshot?label=release&color=FF7A33)](https://github.com/pixelsnis/earshot/releases/latest)
[![macOS 15+](https://img.shields.io/badge/macOS-15%2B-FF7A33)](#install)

[Install](#install) · [Using Earshot](#using-earshot) · [How it works](#how-it-works) · [Credits](#credits-and-licence)

</div>

---

Most headphone EQ apps hand you a graph and a dozen sliders. Earshot skips that:

1. Pick your headphones (4,851 built in, or start from scratch).
2. Play a song you know well.
3. Choose the side you prefer across bass, warmth, vocals, and treble (loudness-matched, usually 12 to 14 picks).
4. Click **Done**. The EQ stays on for everything your Mac plays.

<div align="center">

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/screenshots.png">
  <img src="docs/preview.webp" width="800" alt="Earshot in the menu bar: searching for the Sennheiser HD 6XX, comparing two bass levels, picking warmth, vocals and treble, and the finished EQ with its graph and sliders">
</picture>

</div>

## What else it does

- **Per-output profiles**: remembers which EQ goes with each output and switches automatically, leaving Mac speakers alone.
- **Editable afterwards**: tweak four sliders, hold a button to hear the original, or compare against targets like Harman and Diffuse field without losing your picks.
- **Exportable**: save your EQ as a parametric EQ text file or an eqMac preset.
- **Private**: runs on your Mac and never records audio. Its only network use is [checking for updates](#updates).

## Install

Download `Earshot.zip` from the [latest release](https://github.com/pixelsnis/earshot/releases/latest), unzip it, and move `Earshot.app` to `/Applications`. Requires macOS 15+ (Apple silicon or Intel).

- **Audio permission**: macOS asks for audio capture permission the first time you tune.
- **Using eqMac**: quit it first so two EQs aren't stacked.

### Updates

Earshot asks GitHub for the latest release when it opens and once a day after that. When there's a newer one, a dot appears on the **⋯** button; choose **Update to Earshot** in that menu to download it and relaunch. The download replaces your copy only if it's notarized and signed by the same developer. To stop the checks, turn off **Check Automatically** in the same menu. Copies built from source open the download page instead.

<details>
<summary><strong>Build from source</strong> (requires Xcode 26+)</summary>

```sh
git clone https://github.com/pixelsnis/earshot.git
cd earshot
./build.sh
mv Earshot.app /Applications/
open /Applications/Earshot.app
```

</details>

## Using Earshot

Click the menu bar icon to tune or edit your sound. Right-click it to switch between saved profiles.

If nothing is playing when you start, **Play** resumes your last player or opens Spotify or Music. If you like both sides, or can't tell them apart, pick **Either**. When you prefer a change, Earshot asks once more with the sides swapped, so a lucky guess doesn't change your sound. You can also hover over a side to listen to it.

On a finished EQ, the white mark on each slider is the target. Colour to its right means more than the target, to its left less.

Headphones marked **By ear** in the search, such as bone conduction sets, can't be matched to a target, so they start from flat.

### Keyboard shortcuts

| While comparing | |
|---|---|
| <kbd>←</kbd> <kbd>→</kbd> | Keep left or right |
| <kbd>↓</kbd> | Either is fine |
| <kbd>Space</kbd> | Switch sides |
| <kbd>Delete</kbd> | Go back |

| With a finished EQ | |
|---|---|
| Hold <kbd>Space</kbd> | Hear original without EQ |
| <kbd>Delete</kbd> | Undo last change |
| <kbd>Esc</kbd> | Close window |

## How it works

- **System-wide audio**: captures system audio with a Core Audio process tap, applies the filters, and plays it back to the same output.
- **Filter setup**: uses 4 adjustable filters (bass, warmth, vocals, treble) plus up to 5 fixed ones: a gentle treble correction, up to 3 that smooth out the rest of your headphones' response, and one that removes rumble too low to hear.
- **Careful treble**: measurements of the same headphones often disagree in the high treble, so boosts there are kept small and the target line fades out on the graph.
- **Loudness matching**: compares both sides using the song you're playing and your headphones' response.
- **Rig-matched targets**: pairs measurements only with targets from the same kind of measuring rig. B&K 5128 measurements say "Harman style" since there's no official Harman target for that rig.
- **No equal-loudness compensation**: skipped because macOS can't see an external amp's volume knob.

<details>
<summary><strong>Project layout & Xcode</strong></summary>

<br>

| Folder | Contents |
|---|---|
| `Earshot/App` | Launch, menu bar icon, app state, and updates |
| `Earshot/Audio` | Audio capture/playback, player controls, level metering |
| `Earshot/Interface` | SwiftUI views |
| `EarshotCore/DSP` | C code for live filtering, target fitting, headphone search |
| `EarshotCore/EQ` | Filters, tunings, loudness matching, the picks |
| `EarshotCore/Headphones` | Headphone library, data, rig-matched targets |
| `EarshotCore/Sounds` | Saved profiles and output assignments |
| `EarshotCore/Updates` | Reading GitHub releases and checking signatures |
| `EarshotTests` | Audio and EQ tests |
| `Config` | Compiler settings |
| `tools/make_data.py` | Rebuilds headphone data from AutoEq |
| `tools/preview` | Preview animation setup (`record.sh` re-records it) |

Open `Earshot.xcodeproj` to build (<kbd>⌘R</kbd>) or run tests (<kbd>⌘U</kbd>, or `./build.sh test`). `EarshotCore` has no UI code, so tests run without launching the app. No developer account is needed, though signing with your team under **Signing & Capabilities** lets macOS remember audio permission across rebuilds.

</details>

## Contributing

Bug reports and small fixes are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) before you start on anything bigger.

## Credits and licence

Measurements and targets come from [AutoEq](https://github.com/jaakkopasanen/AutoEq) by Jaakko Pasanen (collecting work from oratory1990, Innerfidelity, Super Review, Rtings, and others; full list in [CREDITS.md](CREDITS.md)).

Code is [MIT licensed](LICENSE). The measurement data in `EarshotCore/Headphones/Data` is not covered by that licence and remains the work of its authors.
