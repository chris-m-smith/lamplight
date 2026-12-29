# Working on Lamplight

Lamplight is an Android TV media client for Emby, Jellyfin and Plex, written in Kotlin. It also runs by touch on tablets and phones. `README.md` is the user-facing description. This file is for whoever changes the code.

## Rules that every change must meet

- **Complexity under 10.** No function may reach a cyclomatic complexity of 10. `./gradlew detekt` enforces it and fails the build. Split a function before it gets there.
- **Mutation score above 95%.** The Mutation workflow runs PIT on the `data` package with a threshold of 95. Logic goes in `data` with tests that kill its mutants. The score has been holding at about 98%.
- **No trademarks in the app name or icons.** Server names appear only where the app has to say which server it is talking to.
- **Plain writing.** README, store text, privacy policy and on-screen text use plain declarative sentences. No em-dashes. No promotional wording. No comparisons with other apps.
- **Commit messages state the result.** One line saying what the app now does. Leave out how the problem was found.
- **Fix the whole class of a bug**, not only the case that was reported. Fix bugs found along the way.

## Three builds from one codebase

`app/build.gradle.kts` decides the variant from environment variables.

| | Amazon store | Google Play store | Lamplight With IPTV |
|---|---|---|---|
| How it is built | `STORE_KEYSTORE` set | `STORE_KEYSTORE` set and `STORE_PLAYLISTS=true` | `STORE_KEYSTORE` empty |
| Package | `com.etducky.lamplight` | `com.etducky.lamplight` | `com.etducky.lamplight.full` |
| `BuildConfig.IPTV` (playlists) | false | true | true |
| `BuildConfig.KIOSK` (This device, Apps) | false | false | true |
| Extra manifest | none | none | `app/src/full/AndroidManifest.xml` |

Hard limits, checked by the Store build workflow:

- The Amazon file never contains live TV playlists.
- No store file contains open at power-on, kiosk mode, the Apps section, `BootReceiver`, `HomeAlias`, `RECEIVE_BOOT_COMPLETED` or `SYSTEM_ALERT_WINDOW`.
- A `.full` build is never uploaded to a store.
- Store listings, screenshots and release notes never name or link a playlist source.

Looking up a guide for a playlist that names none is in the Lamplight With IPTV build only, behind `BuildConfig.KIOSK`. It contacts epgshare01.online, and no store build may.

Guard anything that belongs to one variant with `BuildConfig.IPTV` or `BuildConfig.KIOSK`. Store builds ask for the network permission only. Keep it that way unless the owner decides otherwise.

## Where things are

```
app/src/main/kotlin/com/etducky/lamplight/
  LamplightApp.kt      app-wide state: session, servers, caches, music, channel lineup
  MainActivity.kt      one activity: the video surface behind a Compose view
  TrailerActivity.kt   YouTube trailers, in a screen that holds only a web view
  DeviceModes.kt       Android-side device helpers (home app, installed apps, open a web address)
  BootReceiver.kt      open at power-on (IPTV build only)
  data/                logic and server clients. No Compose, no Android UI. Unit tested and mutation tested.
  player/              the video player screen, its options panel, the video stage, music
  ui/                  every other screen, navigation, focus handling, shared components
app/src/full/          manifest additions for the IPTV build
app/src/test/kotlin/com/etducky/lamplight/data/   unit tests
config/detekt.yml      the complexity gate
docs/store/            store assets and how store files are made
```

Useful entry points:

- `data/MediaServer.kt`: the interface all three servers implement. `EmbyServer.kt` serves Emby and Jellyfin. `PlexServer.kt` and `PlexMapping.kt` serve Plex.
- `data/Playback.kt`: `planStream` picks the stream. `triesConversion`, `playbackNotice` and `conversionRefusal` decide what happens when a stream fails.
- `data/DeviceProfile.kt`: what the app tells the server it can play. `opensDirectly` and `codecsFor` decide whether a file is played as it is, repackaged or converted.
- `data/Iptv.kt`, `Channels.kt`, `Guide.kt`: playlists, channel filtering, guide data.
- `ui/Nav.kt`: every route.
- `ui/Focus.kt`: `RememberFocus`, `FreshFocus`, `focusKey`, `initialFocus`.
- `ui/Loading.kt`: `rememberLoad` and `LoadView`. Pass a `cacheKey` so a screen keeps its content and place when it is returned to.
- `player/PlayerScreen.kt`: playback, remote keys, skip intro, channel stepping, up next.
- `player/VideoStage.kt`: the Media3 `PlayerView` that lives in the activity and is shared by all playback.

## How to build and check

The Build and Mutation workflows run on every push to `main`. They are the source of truth.

```
./gradlew detekt              # complexity gate
./gradlew testDebugUnitTest   # unit tests
./gradlew assembleRelease     # the IPTV build, signed with the public test key
./gradlew mutationTest        # PIT; set MUTATION_THRESHOLD=95 to enforce the gate
```

- `lizard app/src/main -l kotlin -C 9 -w` is a quick local check for functions at 10 or above. Detekt counts slightly differently, so the workflow is what decides.
- The Build workflow uploads the artifact `lamplight-github-playlists`, holding `lamplight-github-playlists.apk`. On a push to `main` it also replaces the `latest-build` release with that APK. Store files are never attached to a release. The release notes link to the store listings in `docs/store/LISTINGS.md`.
- The Store build workflow is run by hand. It makes `lamplight-store-google.aab` (with playlists) and `lamplight-store-amazon.apk` (without), and refuses to finish if either breaks a limit above. Its version code is the run number. See `docs/store/README.md`.
- The repository uses SHA-256 object names. `actions/checkout` cannot fetch it, so each workflow clones by hand. If a plain push is refused, use `git -c push.negotiate=true push origin main`.
- The software sound decoder is not in the repository. `tools/sound-decoder/build.sh` builds it from Media3 and FFmpeg into `app/libs/sound-decoder.aar`, and the Build and Store build workflows run it and cache the result, keyed on that script. Both refuse to finish without the decoder in their files. Keep `MEDIA3_TAG` in the script in step with the media3 version in `gradle/libs.versions.toml`. The app finds the decoder by name at run time, so unit tests, detekt and the Mutation workflow need no decoder. FFmpeg is LGPL: never add `--enable-gpl` or `--enable-nonfree`, and keep `SOUND-DECODER-LICENSE.md` true.
- `debug.keystore` in the repository is public and for test builds only. The store upload key is not in the repository and must never be added, read or printed.

## Writing code that passes the mutation gate

Mutation tests cover `com.etducky.lamplight.data.*`. These classes are excluded because unit tests cannot reach them: `EmbyServer*`, `PlexServer*`, `SeerrClient*`, `Session*`, `PhoneLink*`, `PlaylistClient*`, `PlaylistFetchKt`, generated serializers and companions.

- Put decisions in small pure functions in `data` and test both sides of every condition, including the boundary value.
- Mark classes that only hold values with `@DoNotMutate` (`data/DoNotMutate.kt`).
- Avoid inline shortcuts whose mutants cannot be told apart: `any`, `none`, `all`, `count`. Use `firstOrNull { ... } != null` or `x in list.map { ... }`.
- Prefer `withIndex().map` to `mapIndexed`, and `listOfNotNull(x.takeIf { ... })` to an early `return emptyList()`.
- Build JSON from maps, not from builder lambdas.
- Add new fields at the end of a data class with a default. Tests construct these classes by position.
- About 14 survivors are produced by the Kotlin compiler itself (coroutine state machines and string null checks). They are expected.

## Things that are easy to get wrong

- **Remote keys during playback.** While a video plays, key presses go to the `PlayerView`, not to Compose. A Compose button drawn over the video cannot be focused or pressed with the remote. Handle the key in `stage.keys` in `PlayerScreen.kt`, as skip intro and channel stepping do. A panel that needs real focus calls `stage.yieldFocus()` first, as the options panel does.
- **Web views.** A web view embedded in the Compose interface plays sound with no picture on Fire TV. Anything that shows web video goes in its own activity that holds only the web view, as `TrailerActivity` does.
- **Screens must keep their place.** A list that reloads from the first page loses the card the viewer came from. Give `rememberLoad` a `cacheKey`, and keep paged grids in `app.screenCache` or `app.browseCache`.
- **First focus.** Use `initialFocus()` for the element a new screen starts on. Do not rely on the device to pick it.
- **Fire OS.** Fire TV does not allow a replacement home screen, so kiosk mode is hidden there. Its web view and its remote differ from Google TV. Test on both.
- **The server is not always the owner's.** An account may not be allowed to convert video. The server says so with `SupportsTranscoding=false`, and the app must explain that instead of failing.
- **One activity instance.** `MainActivity` is `singleTask`. In kiosk mode the Home button arrives in `onNewIntent` and returns to the first screen.

## Adding a feature

1. Put the decision logic in `data` as pure functions, with tests.
2. Build the screen or player change on top of it in `ui` or `player`.
3. Guard it with `BuildConfig.IPTV` or `BuildConfig.KIOSK` if it does not belong in every build.
4. Update `README.md` when what the app does has changed, and `PRIVACY.md` when the app contacts a new service.
5. Push, then wait for both the Build and Mutation workflows. Report the result, and say plainly what was not run on a device.

## The iPad app

`ipad/` holds a separate app for iPad, written in Swift. It shares the design above and none of the code. `ipad/README.md` describes it.

- `ipad/LamplightCore/` is a Swift package with the logic and the server clients, the counterpart of `data/`. It has no SwiftUI and no UIKit. `ipad/App/` holds the screens and the player.
- The same rules apply. `swiftlint lint --strict` is the complexity gate. Muter runs the mutation tests on `LamplightCore` with a threshold of 95, and the score is read by `ipad/mutation_score.py`.
- The iPad build and iPad mutation tests workflows run only when `ipad/` changes, and the Android workflows skip those changes. Both iPad workflows use the `macos-26-intel` runner. The mutation run takes about 45 minutes.
- No Mac is needed to work on it, and none is available in the cloud workspace. Push and read the workflow results.
- Rewrite a ternary as `if` and `else` when Muter reports its swapped form as surviving although a test covers both sides. Use `lock.withLock` in place of `lock()` and `unlock()`, so no line can be removed without a test failing.
- Live TV playlists are switched off at build time with `LAMPLIGHT_PLAYLISTS=NO`. Guard anything that belongs to them with `Features.playlists`.
- The iPad TestFlight workflow signs a build and uploads it, and is run by hand. The iPad screenshots workflow captures the store pictures from the simulator, signed in to a demo server.
- Looking up a guide for a playlist that names none is not in the iPad app, because it goes to the App Store.

## Known gaps

- Plex has no Trailer button and no up-front repackaging of files the player cannot open.
- The address the app builds to ask a server for a converted stream (`convertedPath` in `Playback.kt`) has unit tests only. It has not been confirmed against a real server.
- The touch layout for tablets and phones has not been tested on a device.
