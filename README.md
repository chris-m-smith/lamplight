# Lamplight

A small Android TV client for Emby, Jellyfin and Plex servers. One Kotlin app runs on Google TV, on Fire OS, and by touch on tablets and phones.

This is an independent project. It is not affiliated with or endorsed by Emby, Jellyfin or Plex.

## Contents

- [Three builds](#three-builds)
- [Get the app](#get-the-app)
- [Install on a TV](#install-on-a-tv)
- [First run](#first-run)
- [What it does](#what-it-does)
- [Live TV playlists](#live-tv-playlists)
- [This device: open at power-on, kiosk mode and Apps](#this-device-open-at-power-on-kiosk-mode-and-apps)
- [Connecting a requests server](#connecting-a-requests-server)
- [What differs by server](#what-differs-by-server)
- [iPad](#ipad)
- [Working on the code](#working-on-the-code)

## Screenshots

| Home | Discover |
| --- | --- |
| ![Home screen](docs/screenshots/home.png) | ![Discover screen](docs/screenshots/discover.png) |

| Sign in | Profiles and playback defaults |
| --- | --- |
| ![Sign-in screen](docs/screenshots/sign-in.png) | ![Profiles screen](docs/screenshots/profiles.png) |

| A title's page |
| --- |
| ![Detail screen](docs/screenshots/detail.png) |

The account and server names in these pictures are placeholders.

## Three builds

The same code produces three apps. Which one you get depends on where it came from.

| | Lamplight on Amazon | Lamplight on Google Play | Lamplight With IPTV |
|---|---|---|---|
| Where it comes from | Amazon Appstore | Google Play | This repository: the Build workflow, or your own build |
| Package name | `com.etducky.lamplight` | `com.etducky.lamplight` | `com.etducky.lamplight.full` |
| Emby, Jellyfin and Plex | Yes | Yes | Yes |
| Live TV from the media server | Yes | Yes | Yes |
| Live TV playlists (M3U and XMLTV) | No | Yes | Yes |
| Open at power-on | No | No | Yes |
| Kiosk mode | No | No | Yes, except on Fire TV |
| Apps section | No | No | Yes |
| Permissions | Network | Network | Network, run at startup, display over other apps |

A store app and Lamplight With IPTV install side by side, each with its own sign-ins and settings. A build from this repository cannot be submitted to a store in place of the store app, because its package name differs. [docs/store/README.md](docs/store/README.md) covers how store builds are made and checked.

## Get the app

**From a store.**

- [Lamplight on Google Play](https://play.google.com/store/apps/details?id=com.etducky.lamplight)
- [Lamplight on the Amazon Appstore](https://www.amazon.com/gp/mas/dl/android?p=com.etducky.lamplight), for Fire TV
- [Lamplight for Media Servers on the App Store](https://apps.apple.com/app/id6847344834), for iPad

**Download a build.** [lamplight-github-playlists.apk](../../releases/latest/download/lamplight-github-playlists.apk) is always the newest Lamplight With IPTV. Every push to `main` runs the Build workflow, and a build that passes replaces the file on the [latest build release](../../releases/latest). The release notes say which version and commit it was built from.

**Or build it yourself.**

1. Install Android Studio and open this folder.
2. Let Gradle sync. Accept any SDK downloads it asks for.
3. Run `./gradlew assembleRelease`.

The APK is written to `app/build/outputs/apk/release/app-release.apk`. It is the same app as the downloaded one. Both are signed with the test key in this repository, which is public, so each build installs over the last.

## Install on a TV

1. Turn on developer options.
   - Fire TV: Settings > My Fire TV > About, then press select on the device name 7 times.
   - Google TV: Settings > System > About, then press select on the build number 7 times.
2. Turn on ADB debugging in developer options. On newer Google TV devices this is Wireless debugging, which shows its own address and port.
3. From a computer on the same network:

```
adb connect <tv-ip>:5555
adb -s <tv-ip>:5555 install -r lamplight-github-playlists.apk
```

Use the port the TV shows if it is not 5555. `install -r` updates the app in place and keeps sign-ins, playlists and favorites.

## First run

- **With a media server:** the sign-in screen takes a server address, a username or email, and a password, and works out which kind of server the address is. Emby and Jellyfin sign in at the address. For a Plex server's address, or with the address left empty, the email and password sign in to the Plex account and the app offers the servers that account can use. "Use a Plex link code" shows a code to enter at plex.tv/link, for Plex accounts that have no password or use two-step verification.
- **With playlists only:** press "Live TV playlists" on the sign-in screen and add one. The app then opens straight into Live TV. See [Live TV playlists](#live-tv-playlists).

An address with no port, or with port 443, is treated as https.

## What it does

**Servers and profiles**

- Add as many servers as you like from Profiles. Every sign-in is saved with its server, and you switch between them without signing in again. Profiles can be on different servers and different kinds of server. Tokens are saved and passwords are not.
- Plex lists every server the account can use, its own and those friends share with it.

**Browsing**

- Home screen with Continue watching, Next up, Recently added and Libraries.
- The buttons along the top of Home can be rearranged. Hold Select on one to pick it up, move it with Left and Right, and press Select to put it down.
- One browse screen for every library and for server-wide search, with a search box and a row of filter chips: sort by, type, unwatched, favorites, genre and decade. Sort by comes first and orders the grid A to Z, by recently added, by release date or by rating.
- Poster cards show a check mark when watched and a bar for partly watched items.
- Grids load more as you scroll and keep their place when you come back from a detail page.
- Suggestions drawn only from your library: rows on Home based on what you watched, and "More like this" on each title's page.

**Title pages**

- Movie and episode pages with resume, start over, watched, favorite, and audio and subtitle pickers. The picks apply to direct streams and to server transcodes.
- A title's page has a Trailer button when the server lists a trailer. A trailer file on the server plays in the app's player. A trailer on YouTube plays in YouTube's embedded player inside the app (Emby and Jellyfin).
- Under each title: the day it was released or aired, rating, length, audience score and genres. A series shows the years it ran and its network. The episode under the remote shows the same line.
- An episode's page has "Go to series", and its "More like this" row shows titles like its series.
- Series pages with seasons and episodes, and a "More like this" row below the episodes. In the episode row, Select plays and holding Select opens the episode's page.
- A version picker when the server holds a title more than once, for example in 4K and in 1080p.

**Playback**

- Playback of the original file when the device can decode it, and server HLS transcoding when it cannot.
- A file the player cannot open, such as M2TS or WMV, is repackaged by the server before it plays. Video and sound the device already plays are copied, so quality is kept (Emby and Jellyfin).
- Options during playback: picture size (original, fill, stretch, or zoom to remove black bars), resolution, frame rate, version, audio track and subtitles. Pick the gear in the player's controls, press Menu, or press Up while the controls are hidden. Audio and subtitles are both chosen there. A list with more than four choices is folded up to the one in use, with a button that shows the rest. On a touch screen there is an Options button.
- Default audio and subtitle languages, set on the Profiles screen, replace the track a file or server marks as default.
- Select brings up the player's controls. Above them are the title, its age rating, its audience score and its studio. An episode shows the rating and studio of its series when it has none of its own. Playback details in the options adds how the stream is played: its source, format, size, dynamic range, decoder and frames shown. It is hidden until turned on, and the choice is kept.
- Sound timing in the options moves the sound earlier or later against the picture, 50 ms per press and up to 5 seconds either way, to line up sound that is out of step. It changes at once and is kept for that title until the app closes.
- Back closes the player's controls or options first, and leaves the video only from a bare picture.
- When an episode ends, the next one starts after a 10 second countdown.
- Skip intro button while the intro plays, on servers that have intro markers.
- Audio passthrough for Dolby and DTS when the TV or receiver reports support.
- Progress reporting, so resume and watched state stay in sync with other clients.
- A stream that fails says what the server answered, such as error 404.
- A software sound decoder is built in for DTS, Dolby TrueHD, Dolby Digital and Dolby Digital Plus. A file with that sound plays as it is on a device that has no decoder of its own for it, and the server does not convert it. The device's own decoder, or the TV or receiver, is used first when there is one.
- When only part of a file needs converting, such as its sound, the server is asked to copy the rest untouched. That starts sooner than converting the whole file (Emby and Jellyfin).
- A title that has not started after a few seconds says what it is waiting for. When the server is converting it, the message gives the server's reason, such as a sound format the device cannot play or a bitrate limit set on the server.

**Search by voice**

- A microphone button sits beside each search box. Devices with the Android speech recognizer (Google TV, phones, tablets) listen directly.
- Fire OS does not offer voice input to apps. There the button shows a QR code and address for a page to open on a phone on the same Wi-Fi. What is typed or spoken on the phone becomes the search. The page is served only while that panel is open, takes search text only, and its address carries a fresh random code each time.

**Live TV**

- Live TV is one menu entry, whether the channels come from the media server, from playlists or both.
- A guide with one row per channel covering the next six hours, and the server's recordings. The guide is a timeline that moves sideways as the remote moves through it, with every row moving together. Each program sits where its times put it, and the guide is read again every few minutes while it is on screen.
- Search channels by name, filter by group, and star channels as favorites. "Favorites only" and the chosen group are remembered.
- While a channel plays, Left and Right change channel, as do the channel buttons on a remote that has them. The channels are stepped through in the order Live TV last listed them, so a group, a search or "Favorites only" narrows what the remote steps through.

**Music**

- Album grids with the same search and filters, album pages, and album playback that carries on while you browse, with a mini player along the bottom.

**Discover**

- Connect a Seerr requests server to see what is popular, watch what is already on your server, and request the rest. Filter chips narrow it to movies or series, to what is on your server, to a genre, to a streaming service, to your watchlist on the requests server, or to the titles you have requested. Sort by orders the grid by what is popular, what was added to your server lately, release date or rating. Requested titles appear in the rest of the app only once they have arrived. When the requests server turns a request down, the title's page shows the reason it gave. A title's page can also put it on your watchlist or take it off.

**Tablets and phones**

- The same screens work by touch, in landscape. Screens shorter than a television picture are drawn smaller so whole layouts fit. This part is newer and less tested than the television side.

**Not included:** scheduling recordings, scrolling the guide past three hours, browsing music by artist or playlist, music that keeps playing after you leave the app, photos, Plex live TV, Plex Home user switching, and Emby Connect sign-in.

## Live TV playlists

In Lamplight With IPTV and in the Google Play app. Lamplight supplies no channels. You add the address of a playlist you are entitled to use.

1. Open "Live TV playlists" from the sign-in screen or Profiles, or "Playlists" inside Live TV.
2. Enter a name and the address of an M3U playlist. The app checks that the address loads channels before saving it.
3. Optionally enter guide addresses (XMLTV, plain or `.gz`). Several addresses can be entered, separated by spaces or commas. When the field is left empty and the playlist names no guide, Lamplight With IPTV looks one up: it reads the countries from the channel ids and fetches the guide for each of the three largest from epgshare01.online.

How the guide is chosen:

- Addresses you enter are used.
- With none entered, the playlist's own guide list is used when it names three or fewer (the `x-tvg-url` or `url-tvg` value on its first line).
- A playlist that names more than three gets no guide until you enter the ones you want. The app says so when you add it.
- Programme titles appear for channels whose `tvg-id` matches a channel id in the guide. Only letters and digits are compared, so `ABCNews.us` matches `ABC.News.us`, and a feed added after an at sign, as in `News.us@East`, is ignored. A channel whose id finds nothing is matched by its name, and failing that by its name without the feed at its end, such as East or HD. A feed matched that way shows the other feed's schedule moved to its own time: a West or Pacific feed three hours after East, and a "+1" channel one hour after its parent. Feeds with no fixed distance from the main one, such as Mountain, are not matched this way. The guide screen says how many channels the guide covers, and how each guide did: whether its address answered, how many of the playlist's channels it knows, and whether it has anything listed for now. The guide is read from four hours ago to twelve hours ahead.

Other details:

- Entries that no player can open are left out: web pages on video sites, addresses that are not http or https, and placeholders with no address.
- Headers a channel asks for are sent: `#EXTVLCOPT:http-user-agent`, `#EXTVLCOPT:http-referrer`, and `|Name=value` after an address.
- There is no edit button. To change a playlist, remove it and add it again. Favorites are kept, because they are stored by stream address.
- Playlists and favorites belong to the device. They are not tied to a profile.

## This device: open at power-on, kiosk mode and Apps

Lamplight With IPTV only, on televisions. Everything here is off until you turn it on. The "This device" button is on the sign-in screen, the Profiles screen and the Live TV bar.

**Open at power-on**

1. Turn on "Open at power-on" under "This device".
2. Run the command the screen shows, once, from a computer:

```
adb -s <tv-ip>:5555 shell appops set com.etducky.lamplight.full SYSTEM_ALERT_WINDOW allow
```

Android blocks apps from opening themselves until that permission is given, and televisions have no settings screen for it. Lamplight draws nothing over other apps. After a restart the device's own home screen shows first and Lamplight takes over once the device announces it has started. On a Fire TV with Fire OS 8 that took about 40 seconds. Waking from sleep is not a restart. The grant lasts until the app is uninstalled.

**Kiosk mode**

Kiosk mode makes Lamplight the home screen, so the Home button and power-on both land in it. Pressing Home from anywhere in Lamplight returns to its first screen. It is not offered on Fire TV, which does not allow home screen replacements.

1. Under "Apps", choose the other apps you still want to reach, and check that "Device settings" opens Settings.
2. Turn on "Kiosk mode". The screen lists the home apps found on the device and the commands that switch them off.
3. Run those commands from a computer. On a Chromecast with Google TV they are:

```
adb shell pm disable-user --user 0 com.google.android.apps.tv.launcherx
adb shell pm disable-user --user 0 com.google.android.tungsten.setupwraith
```

To undo it, run `adb shell pm enable <package>` for each, then turn Kiosk mode off. Kiosk mode stays on while Lamplight is the only home screen, because turning it off then would leave the Home button with a black screen. The screen lists the commands that switch the device's own home app back on. Keep debugging turned on before you start. If it is off and something goes wrong, the way back is a factory reset.

**Apps**

The Apps section opens other apps on the device, which is how they stay within reach in kiosk mode. "Choose apps" lists every app that can be opened. Tick the ones to show. An app store in the list lets you install more.

## Connecting a requests server

Discover needs a Seerr server (the successor to Overseerr and Jellyseerr). Open Discover from Home and fill in:

- **Requests address**: where you open Seerr in a browser, for example `requests.example.com`. An address with no port is treated as https.
- **Email or username, and password**: the account you sign in to Seerr with in a browser. Lamplight asks the server which kinds of account it accepts. An email address signs in as a local Seerr account. A username signs in as an Emby or Jellyfin account, when the server allows that. Lamplight sends the credentials once and keeps only the session it gets back, which lasts about 30 days.

With a Plex profile there is no name or password. Lamplight signs in to Seerr with your Plex account.

API keys are not supported. Disconnect, on the Discover screen, forgets the session. When the server accepts 4K requests, a title's page offers "Request in 4K" as well.

## What differs by server

| | Emby | Jellyfin | Plex |
|---|---|---|---|
| Sign-in | Username and password | Username and password | Link code |
| Favorites | Yes | Yes | No |
| Live TV and guide | Yes | Yes | No |
| Skip intro | Chapter markers | Media segments (10.10 and later) | Intro markers |
| Direct play decision | Made by the server | Made by the server | Made by the app from the file's codecs |
| Filter chips | All | All | One item type at a time |

Jellyfin support targets 10.9 and later. Requests use the `Authorization: MediaBrowser` header and no `/emby` prefix, which is what Jellyfin 12 requires.

## Look and feel

- The artwork carries the color. The interface uses five tones: ink, slate, mist, paper and one lamp yellow for progress and the main action on a screen.
- Type is Barlow, with Barlow Condensed for titles. Both are bundled under the SIL Open Font License (see `FONT-LICENSE.txt`).
- Home and detail pages put the focused item's backdrop behind the screen, with its title, facts and summary at the top left.
- A summary that is cut short says Read more. Select it with the remote, or tap it, to read the whole text. Up and down scroll it, and back closes it. On iPad, a tap opens the whole summary in place.
- Libraries are buttons along the top of Home, next to Search and the profile.
- Coming Back to a screen puts focus on the card you left. Screens redraw from their last content at once and refresh underneath.
- A show opens on the season you are in, with a button for the next episode. In the episode row, select plays and holding select opens the episode's page.
- Errors say what happened and offer Try again.

## iPad

An iPad version lives in [`ipad/`](ipad/README.md). It is a separate app written in Swift, with the same sections as the Android app: sign-in for Emby, Jellyfin and Plex, Home, browsing and search, title pages, the player and its options, music, Discover and requests, live TV from the server, live TV playlists, trailers, profiles and playback defaults.

It has no kiosk mode, no open at power-on and no Apps section, because iPadOS does not allow an app to do those. It is in the App Store as [Lamplight for Media Servers](https://apps.apple.com/app/id6847344834). The iPad build workflow builds it for the simulator on every change.

## Working on the code

**Checks**

```
./gradlew test           # unit tests
./gradlew detekt         # fails on any function with cyclomatic complexity of 10 or more
./gradlew check          # both of the above plus Android lint
./gradlew mutationTest   # changes the logic one piece at a time and checks that a test notices
```

The complexity limit is set in `config/detekt.yml`.

Mutation tests cover the logic in the `data` package, and the build fails below a score of 95 percent. Three kinds of code are left out. Classes that only hold values are marked `@DoNotMutate`. Classes that talk to a network or to Android storage (the server clients, the session, the phone search link and the playlist loader) are excluded in `app/build.gradle.kts`. Null checks the compiler adds for Kotlin callers are compiled out of the mutation run. The mutants that still survive are checks the compiler generates inside coroutines and around JDK string calls, which no test can make fail.

**Workflows**

| Workflow | Runs | Produces |
|---|---|---|
| Build (`build.yml`) | Every push | detekt, unit tests, and the `lamplight-github-playlists` artifact |
| Mutation tests (`mutation.yml`) | Every push | The mutation score and report |
| Store build (`store.yml`) | By hand | `lamplight-store-google.aab` and `lamplight-store-amazon.apk`, signed with the store key held in repository secrets |

**How the builds are made**

`app/build.gradle.kts` decides from the environment. With no store key present it makes the full build: the `.full` package name, `BuildConfig.IPTV` and `BuildConfig.KIOSK` turned on, and `app/src/full/AndroidManifest.xml` merged in, which holds the start-up receiver, the home-screen entry and the extra permissions. With the store key present none of that is included. Playlists are then on only when `STORE_PLAYLISTS` is `true`, which the store workflow sets for the Google Play bundle and not for the Amazon APK. The workflow fails if either finished file is not what its store should get.

**Layout**

```
app/src/main/kotlin/com/etducky/lamplight/
  LamplightApp.kt       app-wide session and API objects
  MainActivity.kt       hosts the video surface and the Compose UI, routes remote keys
  BootReceiver.kt       opens the app after start-up when that is turned on
  DeviceModes.kt        the parts of power-on, kiosk mode and Apps that ask Android
  data/
    Models.kt           the shapes of the servers' answers
    Session.kt          saved profiles, playlists, favorites and settings
    MediaServer.kt      what every kind of server must provide
    EmbyServer.kt       Emby and Jellyfin
    PlexServer.kt  PlexModels.kt  PlexMapping.kt   Plex, and translation into the app's shapes
    Seerr.kt            the requests server behind the Discover section
    Playback.kt         picks direct stream or transcode from the server's answer
    DeviceProfile.kt    what the device tells the server it can play
    Defaults.kt         default audio and subtitle languages
    Browse.kt           filter chips and their translation into query parameters
    Locate.kt           finds a requested title in the library
    Guide.kt            lays programs out across the guide window
    Iptv.kt  PlaylistFetch.kt   playlists and guides: reading, parsing and loading
    Channels.kt         channel search, group filter and favorites
    Apps.kt  DeviceModes.kt     the logic behind Apps, power-on and kiosk mode
    PhoneLink.kt        the phone search page
    Menu.kt  Errors.kt  DoNotMutate.kt
  player/
    DeviceCodecs.kt     reads decoder and passthrough support from the device
    Players.kt          shared player setup and progress reports
    VideoStage.kt       the video surface under the interface
    PlayerScreen.kt     video, recordings and live channels, skip intro, next episode
    PlayerOptions.kt    the options panel during playback
    MusicPlayer.kt  NowPlayingScreen.kt   the app-wide music player and its full-screen view
  ui/
    Nav.kt              routes
    Theme.kt            colors, type, and the one button and one card style
    Touch.kt            touch input and scaling for tablets and phones
    Focus.kt            remembers where the remote was on each screen
    Loading.kt          loading, cached redraw, errors with retry
    Components.kt       artwork, backdrop, poster and landscape cards, rows, grids
    Paging.kt           page-at-a-time loading and the grid cache
    Filters.kt          the chip row and its pickers
    Voice.kt  PhoneSearch.kt  TextEntry.kt   voice button, phone search panel, text fields
    BrowseScreen.kt     search box, voice button, chips and grid
    LiveTvScreen.kt  PlaylistsScreen.kt     guide, channel filters, playlists
    DeviceScreen.kt  AppsScreen.kt          power-on, kiosk mode and the Apps section
    DiscoverScreen.kt   popular titles, search, and the request page
    MiniPlayer.kt       music bar shown while browsing
    LoginScreen.kt  ProfilesScreen.kt  HomeScreen.kt  DetailScreen.kt  AlbumScreen.kt
app/src/full/AndroidManifest.xml   entries only builds outside the stores have
docs/store/                        store listing text, graphics and release steps
PRIVACY.md                         what the app stores and sends
```

## Known limits

- Plain http is still accepted for servers addressed by another port, such as 8096.
- The guide covers three hours and cannot be scrolled further.
- A playlist cannot be edited in place.
- Open at power-on and kiosk mode need commands run from a computer.

## License

MIT. See [LICENSE](LICENSE). The bundled fonts are under the SIL Open Font License, in `FONT-LICENSE.txt`. The software sound decoder is FFmpeg under the LGPL, joined to the player by AndroidX Media3 under the Apache License 2.0. `SOUND-DECODER-LICENSE.md` has the details and how it is built.
