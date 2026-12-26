# Lamplight privacy policy

Last updated: December 12, 2026

Lamplight is a free, open source app for playing media from servers you choose. It is published by ET Ducky LLC. The source code is at https://github.com/chris-m-smith/lamplight.

## What Lamplight collects

Nothing. Lamplight has no accounts of its own, no analytics, no advertising and no crash reporting. ET Ducky LLC receives no information from the app.

## What stays on your device

Lamplight stores these on the device so you do not have to sign in again:

- The address of each media server you add.
- The user name and the access token the server issued when you signed in. Passwords are sent to the server once to sign in and are not stored.
- The address and session of a requests server, if you connect one.
- Your settings, such as menu order and default languages.
- The addresses of live TV playlists and guides you add, and the channels you star, in versions of the app that have playlists.

Removing a profile, disconnecting the requests server, or uninstalling the app deletes this information.

## Where Lamplight connects

Lamplight connects to services you set up, and to YouTube when you choose to play a trailer that is hosted there:

- The media servers you add (Emby, Jellyfin or Plex). The app sends your sign-in, your browsing and your playback progress to that server, as any client for it does. The server's owner decides how that is handled.
- plex.tv, only when you sign in to a Plex account, to complete the sign-in and list the servers you can reach. With a link code, no password passes through the app. With an email and password, the app sends them to plex.tv once and does not keep them.
- A requests server (Seerr, Overseerr or Jellyseerr), only if you connect one. Posters shown from it load from the picture addresses that server supplies.
- The playlist and guide addresses you add, and the channel addresses inside those playlists, in versions of the app that have playlists. Lamplight supplies no playlists or channels. Whoever runs those addresses sees the requests, as with any player. In the version called Lamplight With IPTV, a playlist added with no guide address has a guide looked up for it at epgshare01.online, a site that is not run by ET Ducky. That site sees the request for its list of guides and for the guide files of the countries the playlist's channels are from. Entering a guide address of your own turns the lookup off for that playlist.

When you press Trailer on a title whose trailer is on YouTube, Lamplight shows it in YouTube's embedded player. YouTube receives that request, may store cookies inside the app's web view and may show ads, under Google's privacy policy. Nothing is sent to YouTube until you press Trailer.

Lamplight allows plain http connections because many home servers do not use https. A connection over plain http is not encrypted. Use an https address when your server has one.

## Voice search

On devices that offer it, the microphone button opens the device's own speech screen. The audio is handled by the device maker's service under its policy. Lamplight receives only the recognized text and uses it as the search term.

## Children

Lamplight is not directed at children and collects no information from anyone.

## Changes and contact

Changes to this policy are published in this file. Questions can be raised at https://github.com/chris-m-smith/lamplight/issues.
