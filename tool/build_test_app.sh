#!/bin/bash
# Builds the test app for Android and Windows, which stands next to the real
# app and has a pretend event inside. From the project folder, in Git Bash:
#   bash tool/build_test_app.sh 1        (the number of this test: 1, 2, 3...)
# The files go to build/test_app. How to publish them: UPDATING.md.
set -o pipefail
N=$1
[[ "$N" =~ ^[1-9][0-9]?$ ]] || { echo "Give the number of this test, like 1"; exit 1; }
V=$(sed -n 's/^version: *\([0-9.]*\)+.*/\1/p' pubspec.yaml)
IFS=. read -r a b c <<< "$V"
TEST="$V-test.$N"
# Android only installs over a version with a lower number: 3.2.0-test.1 is 302001.
CODE=$((a * 100000 + b * 1000 + c * 100 + N))
export ELYSIUM_TEST_APP="V$a.$b"
OUT=build/test_app; LOG=build/test_app/logs; WIN=build/windows/x64/runner/Release
rm -rf "$OUT"; mkdir -p "$LOG"
MSYS_NO_PATHCONV=1 attrib -R 'build\*' /S /D
flutter pub get > "$LOG/pub.log" 2>&1 || { echo "pub get failed"; exit 1; }
flags=(--release --no-pub -t lib/demo/main.dart
  --dart-define=SUPABASE_URL=https://demo.invalid --dart-define=SUPABASE_KEY=demo
  --dart-define=ELYSIUM_TEST_VERSION="$TEST")

android() {
  flutter build apk "${flags[@]}" --build-name="$TEST" --build-number=$CODE \
    > "$LOG/android.log" 2>&1 < /dev/null || { echo "Android FAILED, see $LOG/android.log"; return 1; }
  cp build/app/outputs/flutter-apk/app-release.apk "$OUT/ElysiumScoutingApp-v$TEST.apk"
}
windows() {
  flutter build windows "${flags[@]}" > "$LOG/windows.log" 2>&1 < /dev/null \
    || { echo "Windows FAILED, see $LOG/windows.log"; return 1; }
  # The build does not add these three, and some PCs do not have them.
  local d f
  d=$(ls -d "/c/Program Files"*/"Microsoft Visual Studio"/*/*/VC/Redist/MSVC/*/x64/Microsoft.VC*.CRT 2>/dev/null | sort -V | tail -1)
  mkdir -p "$OUT/win/Elysium TEST"
  cp -r "$WIN/." "$OUT/win/Elysium TEST/"
  for f in msvcp140.dll vcruntime140.dll vcruntime140_1.dll; do
    cp "$d/$f" "$OUT/win/Elysium TEST/$f" || { echo "Windows WITHOUT $f"; return 1; }
  done
  # A folder inside the zip, so it is never unpacked over the real app.
  python -I -c 'import shutil,sys; shutil.make_archive(sys.argv[1],"zip",sys.argv[2],"Elysium TEST")' \
    "$OUT/ElysiumScoutingApp-v$TEST-windows-x64" "$OUT/win"
}
android & A=$!
windows & W=$!
wait $A; x=$?
wait $W; y=$?
[ $x -eq 0 ] && [ $y -eq 0 ] || exit 1
ls -l "$OUT" | grep Elysium
echo "TEST APP $TEST READY"
