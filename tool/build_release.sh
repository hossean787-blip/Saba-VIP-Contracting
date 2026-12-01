#!/usr/bin/env bash
set -euo pipefail

echo "Running quality gates before release..."
flutter pub get
flutter analyze
flutter test
python3 -m unittest discover -s tests_python -p 'test_*.py'
python3 tool/specialist_checks.py --output dist/SPECIALIST_QA.json

echo "Building release APK..."
flutter build apk --release

echo "Building release App Bundle..."
flutter build appbundle --release

echo "Release artifacts are in build/app/outputs/"
