#!/data/data/com.termux/files/usr/bin/sh
# Puppeteer build, stage 2 — runs natively in Termux (no proot).
# Uses the repo-local aapt + libs if present, else aapt from $PATH.
set -e
APK_DIR=$(cd "$(dirname "$0")" && pwd)
cd "$APK_DIR"
ST="$APK_DIR/build/apkroot"
OUT="$APK_DIR/build/base.apk"

AAPT=${AAPT:-}
if [ -z "$AAPT" ]; then
  if [ -x "$APK_DIR/buildtools/aapt" ]; then
    AAPT="$APK_DIR/buildtools/aapt"
    LD_LIBRARY_PATH="$APK_DIR/buildtools/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
    export LD_LIBRARY_PATH
  else
    AAPT=$(command -v aapt || true)
  fi
fi
if [ -z "$AAPT" ]; then
  echo "aapt not found (expected apk/buildtools/aapt or Termux package 'aapt')"
  exit 1
fi

FRAMEWORK_SRC=${FRAMEWORK_RES:-}
if [ -z "$FRAMEWORK_SRC" ]; then
  for f in "$APK_DIR/buildtools/framework-res.apk" "/system/framework/framework-res.apk"; do
    if [ -f "$f" ]; then FRAMEWORK_SRC=$f; break; fi
  done
fi
if [ -z "$FRAMEWORK_SRC" ] && [ -f "$APK_DIR/build/framework-res.apk" ]; then
  FRAMEWORK_SRC="$APK_DIR/build/framework-res.apk"
fi
if [ ! -f "$FRAMEWORK_SRC" ]; then
  echo "framework-res.apk not found at $FRAMEWORK_SRC"
  exit 1
fi

mkdir -p "$APK_DIR/build"
cp "$FRAMEWORK_SRC" "$APK_DIR/build/framework-res.apk"

echo "== aapt package =="
$AAPT package -f -M AndroidManifest.xml -I "$APK_DIR/build/framework-res.apk" -F "$OUT"

echo "== aapt add =="
cd "$ST"
$AAPT add "$OUT" classes.dex
find assets -type f -exec $AAPT add "$OUT" {} +

echo "== stage 2 done =="
ls -la "$OUT"
