#!/usr/bin/env bash
#
# capture_protocol.sh — one-shot helper (run on YOUR PC, car/phone on adb).
#
# It:
#   1. installs the Rox Control test APK (if present next to this script),
#   2. pulls the OFFICIAL app's APK off the device (for static analysis),
#   3. retrieves the Bluetooth HCI snoop log you recorded while driving the
#      car with the official app.
#
# Then upload the resulting files (official-app.apk and/or btsnoop_hci.log)
# back to the Claude session and the protocol gets decoded there.
#
# Prerequisites on the device (one time):
#   Settings -> Developer options -> "Enable Bluetooth HCI snoop log" = ON
#   (toggle Bluetooth off/on after enabling), then DRIVE THE CAR with the
#   official app so the commands land in the log. Then run this script.
#
# Usage:
#   bash capture_protocol.sh
#
set -euo pipefail

OFFICIAL_PKG="com.roxmotor.stonefo"   # the official Rox app
TEST_APK_GLOB="rox-control*.apk"
OUTDIR="rox_capture_$(date +%Y%m%d_%H%M%S)"

echo "== Rox protocol capture helper =="

command -v adb >/dev/null 2>&1 || { echo "ERROR: adb not found on PATH."; exit 1; }

echo "-- waiting for a device (plug in / authorize USB debugging) --"
adb wait-for-device
DEV_COUNT=$(adb devices | grep -cw "device" || true)
if [ "$DEV_COUNT" -lt 1 ]; then
  echo "ERROR: no authorized device. Run 'adb devices' and accept the prompt."
  exit 1
fi
mkdir -p "$OUTDIR"

# 1) Install our test app if the APK is here.
TEST_APK=$(ls $TEST_APK_GLOB 2>/dev/null | head -1 || true)
if [ -n "$TEST_APK" ]; then
  echo "-- installing test app: $TEST_APK --"
  adb install -r "$TEST_APK" || echo "   (install failed; continuing)"
else
  echo "-- no $TEST_APK_GLOB next to this script; skipping test-app install --"
fi

# 2) Pull the official app's APK(s) for static analysis.
echo "-- locating official app ($OFFICIAL_PKG) --"
if adb shell pm path "$OFFICIAL_PKG" >/dev/null 2>&1; then
  i=0
  adb shell pm path "$OFFICIAL_PKG" | tr -d '\r' | sed 's/^package://' | while read -r p; do
    [ -z "$p" ] && continue
    dest="$OUTDIR/official-app$([ $i -gt 0 ] && echo ".$i").apk"
    echo "   pulling $p -> $dest"
    adb pull "$p" "$dest" || echo "   (pull failed for $p)"
    i=$((i+1))
  done
else
  echo "   official app not installed on this device; skipping APK pull."
fi

# 3) Retrieve the HCI snoop log.
echo "-- retrieving Bluetooth HCI snoop log --"
GOT_LOG=""
for path in \
  /sdcard/btsnoop_hci.log \
  /sdcard/Android/data/btsnoop_hci.log \
  /data/misc/bluetooth/logs/btsnoop_hci.log \
  /data/log/bt/btsnoop_hci.log ; do
  if adb shell "[ -f $path ]" 2>/dev/null; then
    echo "   found $path"
    adb pull "$path" "$OUTDIR/btsnoop_hci.log" 2>/dev/null && { GOT_LOG=1; break; }
    adb shell su -c "cat $path" > "$OUTDIR/btsnoop_hci.log" 2>/dev/null && { GOT_LOG=1; break; }
  fi
done

if [ -z "$GOT_LOG" ]; then
  echo "   direct paths not accessible (normal on Android 9+)."
  echo "   generating a bugreport and extracting the snoop log from it..."
  adb bugreport "$OUTDIR/bugreport.zip" || true
  if [ -f "$OUTDIR/bugreport.zip" ]; then
    if command -v unzip >/dev/null 2>&1; then
      snoop=$(unzip -Z1 "$OUTDIR/bugreport.zip" 2>/dev/null | grep -i 'btsnoop_hci' | head -1 || true)
      if [ -n "$snoop" ]; then
        unzip -o -j "$OUTDIR/bugreport.zip" "$snoop" -d "$OUTDIR" >/dev/null 2>&1 && GOT_LOG=1
        echo "   extracted $snoop"
      else
        echo "   no btsnoop found inside bugreport — is the HCI snoop log enabled?"
      fi
    else
      echo "   unzip not available; open $OUTDIR/bugreport.zip manually and find"
      echo "   FS/data/misc/bluetooth/logs/btsnoop_hci.log"
    fi
  fi
fi

echo
echo "== done =="
echo "Collected in: $OUTDIR/"
ls -la "$OUTDIR" || true
echo
echo "Next: upload these to the Claude session —"
echo "  - $OUTDIR/official-app.apk      (for static UUID/command extraction)"
echo "  - $OUTDIR/btsnoop_hci.log       (for live command decode)"
echo "Then run the decoder there:  python3 tools/parse_btsnoop.py btsnoop_hci.log"
