# Lamplight for iPad

The iPad version of Lamplight. It is a separate app written in Swift. It shares its design with the Android app in `app/` and none of its code.

## What it does

The same as the Android app, by touch:

- One sign-in for Emby, Jellyfin and Plex. An address, username and password sign in to Emby or Jellyfin, whichever the address is. A Plex server's address, or no address, signs in to the Plex account with its email and password. A Plex link code is there as well. Saved profiles switch without a password.
- Home with Continue watching, Next up, suggestions and Recently added. The buttons along the top can be reordered: touch and hold one, then choose Move left or Move right.
- Browsing and search with filter chips for type, unwatched, favorites, genre, decade and sort order.
- Title pages with version, audio and subtitle choices, Convert on server, Watched and Favorite, a Trailer button and More like this. A show opens on the season you are in.
- Under a title: when it was released or aired, its rating, length, audience score, genres and network. Each episode shows when it aired and how it scored.
- A player with skip intro, up next, and options for audio, subtitles, picture size, resolution, frame rate and version. A title that is slow to start says what it is waiting for.
- Music with a bar that stays along the bottom while you browse.
- Discover and requests through a Seerr server, with a Watchlist filter. A request the server turns down says why.
- Live TV from the server with a guide, favorites and channel search, and live TV playlists. The guide shows two hours at a time, with Earlier and Later buttons, and is read again every few minutes.
- Playlist channels are matched to a guide by id, by name, or by another feed of the same channel moved to its own time. The guide screen says how each guide did.
- Playback defaults for audio and subtitle language.

## What differs from the Android app

- Kiosk mode, open at power-on and the Apps section depend on Android. iPadOS does not allow an app to do these, so they are left out.
- The system player opens MP4, M4V and MOV files itself. Every other kind of file is repackaged by the server before it plays, and HEVC is asked for in MP4 segments. A stream that fails is asked for again fully converted, once.
- Subtitles inside an MP4 file and subtitles the server sends with a converted stream are shown by the player. Any other subtitle is burned in by the server. Subtitles are picked on the title page or in the player's options.
- There is no microphone button. The keyboard's own dictation works in every search box.
- The buttons along the top of Home are moved from a menu, with no remote to carry them.

## Layout

```
ipad/
  project.yml        the Xcode project, as XcodeGen input
  App/               the SwiftUI app: screens, the player, navigation
  LamplightCore/     a Swift package with the logic and the server clients. No SwiftUI, no UIKit.
  .swiftlint.yml     the complexity gate
  mutation_score.py  reads the mutation report and enforces the threshold
```

Logic goes in `LamplightCore` with unit tests. Screens in `App` stay thin.

## Rules

The rules in the repository's `CLAUDE.md` apply here too.

- **Complexity under 10.** `swiftlint lint --strict` fails on any function at 10 or above.
- **Mutation score above 95%.** The iPad mutation tests workflow runs Muter on `LamplightCore`. `Transport.swift` is left out because it only hands requests to the system.

## Building

Two workflows run on every push that touches `ipad/`. Neither signs anything.

- **iPad build** (`.github/workflows/ipad.yml`): the complexity gate, the unit tests, then a build for the simulator.
- **iPad mutation tests** (`.github/workflows/ipad-mutation.yml`): Muter, with a threshold of 95.

A third workflow, **iPad TestFlight** (`.github/workflows/ipad-testflight.yml`), is run by hand. It signs the app with the certificate and profile held in repository secrets and uploads it to TestFlight. Its build number is the run number. Untick "Include live TV playlists" to leave playlists out of that build.

A fourth, **iPad screenshots** (`.github/workflows/ipad-screenshots.yml`), is run by hand. It signs in to a demo server in the simulator and saves pictures of the sign-in screen, Home, the library and a title page for the store listing.

On a Mac with Xcode:

```
brew install xcodegen swiftlint
cd ipad
swiftlint lint --strict              # complexity gate
(cd LamplightCore && swift test)     # unit tests
xcodegen generate                    # writes Lamplight.xcodeproj
open Lamplight.xcodeproj
```

## Build switches

| Setting | Default | Effect |
|---|---|---|
| `LAMPLIGHT_PLAYLISTS` | `YES` | `NO` leaves live TV playlists out of the app. |

Pass a switch to `xcodebuild` as `LAMPLIGHT_PLAYLISTS=NO`. Whether playlists go in a build for the App Store is the owner's decision before the first submission.

## Not yet done

- Nothing has run on a real iPad yet.
- The app icon is cut from the 1920 pixel store background and enlarged by 1.4 times. A 1024 pixel original would be sharper still.
- The lock screen shows no controls for music.
