# Lamplight for iPad

The iPad version of Lamplight. It is a separate app written in Swift. It shares its design with the Android app in `app/` and none of its code.

## Layout

```
ipad/
  project.yml        the Xcode project, as XcodeGen input
  App/               the SwiftUI app: screens, the player, navigation
  LamplightCore/     a Swift package with the logic and the server clients. No SwiftUI, no UIKit.
  .swiftlint.yml     the complexity gate
```

Logic goes in `LamplightCore` with unit tests. Screens in `App` stay thin.

## Building

The iPad build workflow (`.github/workflows/ipad.yml`) runs on every push that touches `ipad/`. It runs the complexity gate and the unit tests, then builds the app for the simulator. It signs nothing.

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

Pass a switch to `xcodebuild` as `LAMPLIGHT_PLAYLISTS=NO`.

## What the Android app has that this app does not

Kiosk mode, open at power-on and the Apps section depend on Android. iPadOS does not allow an app to do these, so they are left out.
