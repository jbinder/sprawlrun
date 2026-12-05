# Contributing to SPRAWL//RUN

Thanks for wanting to help. There are several ways in, and only code needs
Flutter installed. Whatever you send in, a form or a pull request both work:
use whichever suits you.

## Translate the interface

The interface is in English and Spanish so far. Translation happens on Weblate,
in the browser, without git. Fixing a word in an existing language is as
welcome as adding a new one.

**[docs/TRANSLATING.md](docs/TRANSLATING.md)** has the link, step-by-step
instructions, the rules, a glossary, and how to translate without Weblate.

Names of places and characters stay as they are in every language, so runners
can talk about the same streets. The story packs are translated on Weblate
too, one component per campaign.

## Write missions

A mission pack is one JSON file. Import it in the app with **RIG → Mission
packs → Import pack** and play it, with no build needed. To ship it with the
app, send it in with [the form](https://github.com/jbinder/sprawlrun/issues/new?template=pack_submission.yml),
or add it in a pull request.
**[docs/MISSION_PACKS.md](docs/MISSION_PACKS.md)** describes the format, and
`assets/missions/sprawl_prime.json` is a worked example. A pack can bring its
own colours too, worn while it is selected: name a theme or carry one whole in
its `theme` field.

## Write a song

The app's songs are JSON files of notes, played live by its own synths, with
no recordings. **[docs/SONGS.md](docs/SONGS.md)** describes the format;
export a shipped song from **RIG → Songs** to start from, and import yours
there to hear it on a run. To ship it with the app, send it in with
[the form](https://github.com/jbinder/sprawlrun/issues/new?template=song_submission.yml),
or add the file to `assets/songs/` in a pull request. It has to be your own
music, not a copy of someone else's.

## Make a colour theme

A colour theme is one JSON file with a name and fourteen colours, each named
for its role. The easiest way to make one is in the app: **RIG → Themes → Make
your own**, then export it with the share button beside it.
A file written by hand imports with **Import theme**, with no build needed. To ship it with
the app, send it in with [the form](https://github.com/jbinder/sprawlrun/issues/new?template=theme_submission.yml),
or add the file to `assets/themes/` in a pull request.
**[docs/THEMES.md](docs/THEMES.md)** describes the format and the readability
rules a theme has to pass, and `assets/themes/glacier.json` is a worked example.
The same file, pasted into a mission pack's `theme` field, dresses that pack.

## Suggest music to run to

[The music page](docs/FIND_MUSIC.md) lists free tracks and albums, recommended by runners, for anyone playing their own files from a folder. Got one that keeps you running? Fill in [the form](https://github.com/jbinder/sprawlrun/issues/new?template=music_suggestion.yml), or add an entry yourself in a pull request. It has to be offered for free by its artist, and your own music is welcome. A 👍 on [a suggestion](https://github.com/jbinder/sprawlrun/issues?q=is%3Aissue+label%3Amusic) helps it along.

## Report a bug or suggest something

Open an [issue](https://github.com/jbinder/sprawlrun/issues/new/choose), or use
**Settings → Contribute** in the app, which fills in the version for you. The
bug form asks for what it usually takes to find a problem that only shows on a
real phone, mid-run: the app version, the phone and its Android flavour, and
whether the screen was off.

## Code

Pull requests are welcome. Before opening one, run:

```bash
flutter analyze   # must stay clean
flutter test
```

GitHub Actions runs the same two on your pull request, and builds the APK. A
red check there shows which test failed.

The [README](README.md) explains the architecture and what the tests cover.
Text a runner reads never goes into the code as a literal. It goes into
`lib/l10n/app_en.arb`, with a description for translators.

## Conduct

Everyone taking part — in issues, pull requests or on Weblate — is asked to
follow the [code of conduct](CODE_OF_CONDUCT.md).
