# PosturePal

PosturePal is a native non-invasive offline macOS menu bar posture detector. It samples the MacBook camera briefly, estimates upper-body posture locally with a MediaPipe helper, compares readings against a personal calibration baseline, and nudges the user gently from the menu bar.

## Detector Setup

```sh
./scripts/setup-detector.sh
export POSTUREPAL_PYTHON="$PWD/.venv/bin/python"
```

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
