# The software sound decoder

Lamplight for Android includes a software decoder for sound formats that many TV devices cannot play themselves: DTS, Dolby TrueHD, Dolby Digital and Dolby Digital Plus. With it, a file with that sound plays as it is and the server does not have to convert it.

The decoder is two pieces of other people's work.

## FFmpeg

The decoding is done by [FFmpeg](https://ffmpeg.org), which is licensed under the GNU Lesser General Public License, version 2.1 or later. The text of that license is at https://www.gnu.org/licenses/old-licenses/lgpl-2.1.html.

- The version is the FFmpeg release tagged `n6.0.1`, unchanged. Its source is at https://github.com/FFmpeg/FFmpeg/tree/n6.0.1 and at https://ffmpeg.org/download.html.
- It is built without `--enable-gpl` and without `--enable-nonfree`.
- Only these decoders are compiled in: `ac3`, `eac3`, `dca`, `mlp`, `truehd`.
- It is in the app as a separate library file, `libffmpegJNI.so`, which the app loads when it starts a player.

`tools/sound-decoder/build.sh` in this repository is the whole build. It names the versions, fetches the sources and runs the build, so anyone can make the library again, change FFmpeg, and build Lamplight with the result. The app's own source is in this repository under the MIT license.

## AndroidX Media3

The piece that connects FFmpeg to the player is the FFmpeg decoder module of [AndroidX Media3](https://github.com/androidx/media), version 1.5.1, under the Apache License 2.0.

## Patents

Some of these sound formats are covered by patents in some countries. This file is about copyright licenses only.
