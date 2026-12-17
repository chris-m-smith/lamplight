#!/usr/bin/env bash
# Builds the software sound decoder that Lamplight bundles: the FFmpeg decoder module of AndroidX
# Media3, with FFmpeg's own decoders for the sound formats many devices cannot play themselves.
#
# FFmpeg is configured by Media3's build_ffmpeg.sh without --enable-gpl and without
# --enable-nonfree, so the result is under the LGPL, version 2.1 or later. Only the decoders named
# below are compiled in. SOUND-DECODER-LICENSE.md in the repository says what that means for the app.
#
# Usage: tools/sound-decoder/build.sh /absolute/path/to/sound-decoder.aar
# Needs: git, a JDK, and the Android SDK at $ANDROID_HOME. The build workflows run it and cache the
# result, keyed on this file, so it runs again only when this file changes.
set -euo pipefail

# Kept in step with the media3 version in gradle/libs.versions.toml.
MEDIA3_TAG="1.5.1"
# The FFmpeg release Media3 recommends for this module.
FFMPEG_TAG="n6.0.1"
# The NDK Media3 names for this module.
NDK_VERSION="26.1.10909125"
# The lowest Android version the module supports.
ANDROID_ABI=21
# Dolby Digital, Dolby Digital Plus, DTS (dca), and Dolby TrueHD with its MLP core.
DECODERS=(ac3 eac3 dca mlp truehd)

OUT="${1:?Give the path the .aar is written to.}"
WORK="$(mktemp -d)"

NDK_PATH="$ANDROID_HOME/ndk/$NDK_VERSION"
if [ ! -d "$NDK_PATH" ]; then
  # "yes" is cut off when the installer has read enough, which is not a failure.
  (yes 2> /dev/null || true) | "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" --install "ndk;$NDK_VERSION" > /dev/null
  test -d "$NDK_PATH" || { echo "The NDK was not installed."; exit 1; }
fi

git clone --quiet --depth 1 --branch "$MEDIA3_TAG" https://github.com/androidx/media.git "$WORK/media"
git clone --quiet --depth 1 --branch "$FFMPEG_TAG" https://github.com/FFmpeg/FFmpeg.git "$WORK/ffmpeg"

MODULE="$WORK/media/libraries/decoder_ffmpeg/src/main"
ln -s "$WORK/ffmpeg" "$MODULE/jni/ffmpeg"
(cd "$MODULE/jni" && ./build_ffmpeg.sh "$MODULE" "$NDK_PATH" "linux-x86_64" "$ANDROID_ABI" "${DECODERS[@]}")

# Devices with 16 KB memory pages load a library only when it is laid out for them.
echo 'target_link_options(ffmpegJNI PRIVATE "-Wl,-z,max-page-size=16384")' >> "$MODULE/jni/CMakeLists.txt"

(cd "$WORK/media" && ./gradlew --quiet :lib-decoder-ffmpeg:assembleRelease)

BUILT="$(find "$WORK/media/libraries/decoder_ffmpeg" -name "lib-decoder-ffmpeg-release.aar" | head -1)"
test -n "$BUILT" || { echo "The decoder module built no .aar."; exit 1; }
unzip -l "$BUILT" | grep -q "jni/arm64-v8a/libffmpegJNI.so" || { echo "The .aar holds no decoder for arm64-v8a."; exit 1; }
unzip -l "$BUILT" | grep -q "jni/armeabi-v7a/libffmpegJNI.so" || { echo "The .aar holds no decoder for armeabi-v7a."; exit 1; }

mkdir -p "$(dirname "$OUT")"
cp "$BUILT" "$OUT"
echo "Sound decoder built: Media3 $MEDIA3_TAG, FFmpeg $FFMPEG_TAG, decoders ${DECODERS[*]}."
