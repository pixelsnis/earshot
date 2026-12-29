# Contributing to Earshot

Thanks for wanting to make Earshot better. It's a small app held to a high bar for craft, and this page says what that means before you spend time on it.

I reply when I can, and I make no promises about how soon.

## What goes where

| You have | Do this |
|---|---|
| A bug | [Report it](https://github.com/pixelsnis/earshot/issues/new?template=bug_report.yml), or send a fix |
| A bug fix, a typo or a docs change | Open a pull request |
| A new feature, a visible design change, or anything that changes how Earshot sounds | [Open an issue](https://github.com/pixelsnis/earshot/issues/new?template=feature_request.yml) first |
| A wrong or missing headphone measurement | Take it to [AutoEq](https://github.com/jaakkopasanen/AutoEq), where Earshot's data comes from |

## Who builds the bigger things

Anyone can open an issue. New features, design changes and sound changes are built only by people I've vetted: design engineers who ship high-quality, carefully crafted work.

To be one of them, DM me [@pixelsnis on X](https://x.com/pixelsnis) or [on Threads](https://www.threads.com/@pixelsnis), and show me work you've shipped. Please wait for my go-ahead before you start building.

## What Earshot stays

These are settled for the foreseeable future, and a pull request that breaks one will be closed, however good it is.

- **A Mac app.** No ports to other platforms.
- **No external dependencies** in the app.
- **No network use.** None at all.

## Making a change

You need macOS 15 or later and Xcode 26 or later. The [README](README.md#working-in-xcode) shows how the code is laid out and how to run it.

- Match the style of the code around your change.
- Keep each pull request to one thing.
- If you chose your own team in Xcode to sign the app, leave that change out of your commit.
- Leave the version number and `CHANGELOG.md` alone. I update them when I release.

## Before you open a pull request

- **Run the sound checks** with `./build.sh test`. They have to pass.
- **If you touched the interface,** add before and after screenshots, screen recordings, or both. Use a recording for anything that moves or responds to input.
- **If you touched the audio,** listen to it on real headphones and name the model.

## AI-assisted work

It's welcome. Say openly what was generated, whether that is part of the change or all of it, and which model you used. You don't need to name the tool around the model.

The work is still yours. You are responsible for testing it and for its quality, and if something goes wrong, the responsibility is yours and not the model's.

## Licence

Your contributions come in under Earshot's [MIT licence](LICENSE).
