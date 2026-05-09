#!/usr/bin/env bash
set -euo pipefail

python3 -m venv .venv
.venv/bin/python -m pip install --upgrade pip
.venv/bin/python -m pip install -r tools/posture_detector/requirements.txt

echo "Detector setup complete."
echo "Run: export POSTUREPAL_PYTHON=\"\$PWD/.venv/bin/python\""
