# PosturePal

PosturePal is a native offline macOS menu bar posture detector. It samples the MacBook camera briefly, estimates upper-body posture locally with Apple Vision, compares readings against a personal calibration baseline, and nudges the user gently from the menu bar.

## Build

```sh
swift build
```

## Run

```sh
swift run PosturePal
```

For camera permission in a polished app bundle, use the packaging script:

```sh
./scripts/package-app.sh
open .build/PosturePal.app
```

## Privacy

- No internet services.
- No analytics.
- No video recording.
- Frames are processed in memory and discarded after each short check.
