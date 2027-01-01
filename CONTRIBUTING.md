# Contributing to Earshot

Thanks for wanting to help out. I reply when I can, though I can't promise a quick turnaround.

## What goes where

| What you have | Where to put it |
|---|---|
| A bug | [Open a bug report](https://github.com/pixelsnis/earshot/issues/new?template=bug_report.yml), or send a fix |
| A bug fix, typo, or docs fix | Open a pull request |
| A new feature, design change, or audio change | [Open an issue](https://github.com/pixelsnis/earshot/issues/new?template=feature_request.yml) first |
| A wrong or missing headphone measurement | Report it to [AutoEq](https://github.com/jaakkopasanen/AutoEq), where Earshot's data comes from |

## Larger changes

Anyone can open an issue. New features, visible design changes, and audio changes are only built by vetted contributors.

If you'd like to take one on, DM me [@pixelsnis on X](https://x.com/pixelsnis) or [on Threads](https://www.threads.com/@pixelsnis) with work you've shipped, and wait for a go-ahead before you start building.

## Ground rules

PRs that cross these lines will be closed:

- **Mac only**: no ports to other platforms.
- **No external dependencies**: the app stays self-contained.
- **No new network access**: the update check against GitHub Releases is the only thing Earshot sends.

## Making a change

Requires macOS 15+ and Xcode 26+. See the [README](README.md) for the project layout and how to build.

- **Code style**: match the style of the surrounding code.
- **Scope**: keep each pull request focused on one change.
- **Signing**: if you set your own team in Xcode, leave that change out of your commit.
- **Releases**: leave the version number and `CHANGELOG.md` alone; I update those on release.

## Before opening a PR

- **Tests**: run `./build.sh test` and make sure everything passes.
- **UI changes**: include before and after screenshots or screen recordings (use a recording for anything that moves or reacts to input).
- **Audio changes**: listen on real headphones and name the model in your PR.

## AI-assisted work

AI-assisted contributions are fine. Note in your PR what was generated (part or all) and which model you used (no need to list the editor or wrapper). You're still responsible for testing the change and standing behind it.

## Licence

Contributions are covered by Earshot's [MIT licence](LICENSE).
