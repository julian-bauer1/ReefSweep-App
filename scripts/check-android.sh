#!/usr/bin/env bash
# Run in Git Bash. No commits, pushes or device installation.
set -euo pipefail
cd "$(dirname "$0")/.."
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --debug --no-pub
echo 'APK: build/app/outputs/flutter-apk/app-debug.apk'
