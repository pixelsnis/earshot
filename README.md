<div align="center">

<img src="docs/icon.png" width="160" alt="Earshot app icon">

# Earshot

**Find your headphones' EQ by ear, from the Mac menu bar.**

[![macOS 15 or later](https://img.shields.io/badge/macOS-15%20or%20later-FF7A33)](#install)
[![Apple silicon and Intel](https://img.shields.io/badge/Mac-Apple%20silicon%20%26%20Intel-FF7A33)](#install)
[![MIT licence](https://img.shields.io/badge/licence-MIT-FF7A33)](LICENSE)

[Install](#install) · [Using Earshot](#using-earshot) · [How it works](#how-it-works) · [Credits](#credits-and-licence)

</div>

---

Search for your headphones, play a song you know well, and keep the side you like, up to eight times. Earshot turns your choices into an EQ and keeps it on for everything your Mac plays.

It starts from a published measurement of your headphones, already corrected towards a well-known target, so every choice is a sensible one.

<div align="center">

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/screenshots.png">
  <img src="docs/preview.webp" width="800" alt="Earshot in the menu bar: searching for the Sennheiser HD 6XX, comparing two bass levels, picking warmth, vocals and treble, and the finished EQ with its graph and sliders">
</picture>

</div>

## Features

- **Tune by listening.** Each pick compares two versions of your own music, matched in loudness so the louder one doesn't win by default.
- **4,851 headphones and earphones built in.** If yours isn't listed, you can still tune it from flat.
- **A sound for every output.** Earshot remembers which sound belongs to which output and switches by itself. Your Mac's speakers are left alone.
- **Your picks against the target.** Switch between your sound and targets such as Harman or Diffuse field at any time. Your picks never change.
- **Everything stays adjustable.** See the graph and the exact filters, move four sliders, or hold a button to hear the original.
- **Take it with you.** Export a sound as a parametric EQ text file or an eqMac preset.
- **Private.** Audio stays on your Mac and is never recorded. Earshot makes no network requests.

## Install

There is no ready-made download yet, so you build Earshot yourself. You need macOS 15 or later to run it, and Xcode 26 or later to build it.

```sh
git clone https://github.com/pixelsnis/earshot.git
cd earshot
./build.sh
mv Earshot.app /Applications/
open /Applications/Earshot.app
```

The app runs on both Apple silicon and Intel Macs.

> [!NOTE]
> macOS asks for permission to capture audio the first time you tune. Earshot needs it to apply the EQ to what you are playing.

> [!TIP]
> If you use eqMac, quit it first. Two EQs at once would both change your sound.

## Using Earshot

1. **Click** the menu bar icon and choose your headphones.
2. **Play a song you know well.** If nothing is on, Play resumes your last player, or opens Spotify or Music.
3. **Pick the side you like**, for bass, warmth, vocals and treble, then once more in finer steps. If you can't hear a difference, choose Same.
4. **Press Done.** The EQ stays on.

Click the icon again to edit your sound, or **right-click** it to switch between saved sounds.

### Keyboard shortcuts

| While picking | |
|---|---|
| <kbd>←</kbd> <kbd>→</kbd> | Keep the left or right side |
| <kbd>↓</kbd> | No difference |
| <kbd>Space</kbd> | Hear the other side |
| <kbd>Delete</kbd> | Go back |

| With a finished sound | |
|---|---|
| Hold <kbd>Space</kbd> | Hear the original, without EQ |
| <kbd>Delete</kbd> | Undo the last change |
| <kbd>Esc</kbd> | Close the window |

You can also hover over a side while picking to keep listening to it.

## How it works

Earshot captures system audio with a Core Audio process tap, filters it, and plays it on the same output. The EQ is four adjustable filters, one for each thing you pick, and up to three fixed ones that correct the rest of the headphone's response.

Measurements are only compared with targets made for the same kind of measuring rig. No official Harman target exists for Brüel & Kjær 5128 measurements, so for those the app says "Harman style".

There is deliberately no equal-loudness (Fletcher-Munson) compensation. It needs the real level at your ears, and macOS cannot see an amplifier's volume knob.

<details>
<summary><strong>Find your way around the code</strong></summary>

<br>

| Folder | What it holds |
|---|---|
| `Earshot/App` | Launch, the menu bar icon and app state |
| `Earshot/Audio` | Captures system audio and plays it back, resumes your music, and measures the level for the moving bars |
| `Earshot/Interface` | The SwiftUI views |
| `EarshotCore/DSP` | The C code: the live filter, the fit from a measurement to a target, and the headphone search |
| `EarshotCore/EQ` | Filters, tunings, loudness matching and the eight picks |
| `EarshotCore/Headphones` | The headphone library, its data, and the targets that suit each measuring rig |
| `EarshotCore/Sounds` | Saved sounds and which output uses each one |
| `EarshotTests` | The sound checks |
| `Config` | Compiler settings that need explaining |
| `tools/make_data.py` | Rebuilds the headphone data from AutoEq |
| `tools/preview` | The scene behind the animation above. `record.sh` records it again |

`EarshotCore` has no interface code, so the tests build it without starting the app.

</details>

### Working in Xcode

Open `Earshot.xcodeproj`. New files in these folders join the project by themselves. Press <kbd>⌘R</kbd> to run and <kbd>⌘U</kbd> for the sound checks, or run `./build.sh test` from Terminal.

It builds without a developer account. To sign with yours, select the **Earshot** target, open **Signing & Capabilities** and choose your team. macOS then remembers the audio permission between builds.

## Contributing

Bug reports and small fixes are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) before you start on anything bigger.

## Credits and licence

The measurements and target curves come from [AutoEq](https://github.com/jaakkopasanen/AutoEq) by Jaakko Pasanen, which collects them from oratory1990, Innerfidelity, Super Review, Rtings and many others. [CREDITS.md](CREDITS.md) lists them all.

Earshot's code is under the [MIT licence](LICENSE). That licence does not cover the headphone data in `EarshotCore/Headphones/Data`, which remains the work of the people who measured it.
