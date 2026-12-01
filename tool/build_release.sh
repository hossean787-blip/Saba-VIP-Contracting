#!/usr/bin/env bash
set -euo pipefail

echo "Running portal server quality gates..."
(
  cd server
  dart pub get
  dart analyze
  dart run tool/smoke_test.dart
)

echo "Preparing licensed PDF font asset..."
bash tool/prepare_fonts.sh

echo "Running Flutter quality gates before release..."
flutter pub get
flutter analyze
flutter test
python3 -m unittest discover -s tests_python -p 'test_*.py' -v
python3 tool/specialist_checks.py --output dist/SPECIALIST_QA.json

echo "Building release APK..."
flutter build apk --release
echo "Building release App Bundle..."
flutter build appbundle --release
echo "Release artifacts are in build/app/outputs/"
