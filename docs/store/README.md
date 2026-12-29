# Publishing Lamplight

Everything the two stores ask for, and where it is in this repository.

## Files

| What | File |
| --- | --- |
| App icon, 512 x 512 (both stores) | `icon-512.png` |
| Small icon, 114 x 114 (Amazon) | `icon-114.png` |
| TV banner, 1280 x 720 (Google Play TV banner, Amazon Fire TV app icon) | `tv-banner-1280x720.png` |
| Feature graphic, 1024 x 500 (Google Play) | `feature-graphic-1024x500.png` |
| Background, 1920 x 1080 (Amazon Fire TV, optional) | `fire-tv-background-1920x1080.png` |
| Privacy policy | `https://github.com/chris-m-smith/lamplight/blob/main/PRIVACY.md` |

Five screenshots for the listings are in `screenshots/`, at 1920 x 1080. They are real captures of the app in which the film and show artwork, titles and descriptions were replaced with original placeholder art and invented names, and the account and server names with placeholders. The layout and controls are unchanged.

New screenshots have to come from a real device, at 1920 x 1080. Both stores want at least three for TV. With the app open on a screen worth showing:

```
adb shell screencap -p /sdcard/home.png
adb pull /sdcard/home.png
```

Do not redirect `adb exec-out screencap` to a file in PowerShell. PowerShell rewrites the image data and the file will not open.

Use the home screen, a title's page, the library with filters, and Discover. Do not capture posters or stills of real films and shows for the listing. Store reviewers reject listings that show content the publisher has no rights to. A library of your own videos or public domain films is safe.

## The upload key

Store builds are signed with a private key that only you hold. Create it once and keep the file and its password somewhere safe. Losing it means asking the stores to reset it.

```
keytool -genkeypair -v -keystore lamplight-upload.jks -alias lamplight -keyalg RSA -keysize 4096 -validity 10000
```

Then add three secrets under the repository's Settings, Secrets and variables, Actions:

- `STORE_KEYSTORE_BASE64`: the key file as base64. In PowerShell: `[Convert]::ToBase64String([IO.File]::ReadAllBytes("$PWD\lamplight-upload.jks")) | Set-Clipboard`, then paste. The full path matters, because PowerShell hands relative paths to .NET from the home folder.
- `STORE_PASSWORD`: the password you chose
- `STORE_KEY_ALIAS`: `lamplight`

Run the "Store build" workflow from the Actions tab. Its `lamplight-store` artifact holds two files. Each run gets a higher version code.

| File | Goes to | Live TV playlists |
|---|---|---|
| `lamplight-store-google.aab` | Google Play | Yes |
| `lamplight-store-amazon.apk` | Amazon Appstore | No |

Upload each file only to the store in its name. Amazon has been removing playlist players from Fire TV, so the Amazon file is built without them.

What keeps the wrong thing out of a store:

- A build made without the store key has the package name `com.etducky.lamplight.full`. Both stores refuse a file whose package name differs from the listing.
- The store workflow checks both finished files. It fails if the Amazon APK has playlists, if the Google Play bundle lacks them, if the package name is wrong, or if either file can open at power-on or act as a home screen.
- The file from the ordinary build is named `lamplight-github-playlists.apk`, the app is labelled "Lamplight With IPTV", and the Profiles screen says which kind of build is running.

Opening at power-on, kiosk mode and the Apps section are only in builds made without the store key, so no store listing shows "run at startup" or "display over other apps".

Because the package names differ, the store build and the GitHub build install side by side, each with its own sign-ins and settings.

## Listing text

**Name:** Lamplight

**Short description (Google Play, 80 characters):**
Play your Emby, Jellyfin and Plex libraries on the TV with one remote.

**Full description:**

Lamplight plays the films, shows, music and live TV on media servers you already use. It works with Emby, Jellyfin and Plex servers, and it is built for a TV remote.

Lamplight does not provide any media. You need access to a media server and an account on it.

What it does:

- Signs in to Emby, Jellyfin and Plex servers. Several servers and profiles can be kept side by side.
- Home screen with continue watching, next up, recently added and recommendations from your library.
- Search with filters for type, genre, year and watched state, and voice search where the device offers it.
- Plays files as they are when the TV can decode them, and asks the server to convert them when it cannot.
- Plays DTS, Dolby TrueHD and Dolby Digital sound on devices that have no decoder of their own for it.
- Audio track, subtitles, resolution, frame rate and version can be changed during playback.
- Default audio and subtitle languages.
- Skip intro, next episode autoplay, and watched and progress marks.
- Live TV with a program guide, and recordings.
- Music with background playback.
- Optional connection to a Seerr, Overseerr or Jellyseerr server to browse and request titles.

Lamplight is free and open source under the MIT license. It has no ads and collects no data. Source code: https://github.com/chris-m-smith/lamplight

Lamplight is an independent project. It is not affiliated with or endorsed by Emby, Jellyfin or Plex.

**Category:** Video Players and Editors (Google Play). Movies and TV, or Utilities (Amazon).

**Price:** Free. No ads, no in-app purchases.

## Answers the consoles ask for

- **Data safety (Google Play) and privacy labels (Amazon):** no data collected, no data shared. Sign-in details go only to the server the user enters.
- **Content rating:** the app itself contains no content. Answer the questionnaires for a media player with no user-generated content, no ads and no purchases.
- **Target audience:** 18 and over is the simplest accurate answer for a client of personal media servers.
- **Ads:** none.
- **Listing links:** `docs/store/LISTINGS.md` holds the links to the store listings. The Build workflow puts them in the notes of the latest build release. Update it when a listing goes live or its address changes.
- **Sign-in for review:** both stores test the app and need a server to sign in to. Give them a server address, user name and password that will keep working during review. Jellyfin runs a public demo server whose current address and login are on jellyfin.org. A review account on your own server with a small library of your own or public domain videos also works. In the testing instructions, give the address, user name and password each on its own line. The sign-in screen has no choice of server kind to get wrong: it works out what the address is.
- **Android TV (Google Play):** under Setup, Advanced settings, Form factors, add Android TV. Upload the TV banner and TV screenshots there. Lamplight has no phone layout, so remove the phone form factor if the console allows it, or expect review notes about it.
- **Fire TV (Amazon):** under device targeting, select Fire TV devices only.
