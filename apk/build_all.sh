#!/data/data/com.termux/files/usr/bin/bash
set -e
APK_DIR=$(cd "$(dirname "$0")" && pwd)
cd "$APK_DIR"

echo "== Stage 1: compile in Termux =="
sh build.sh

echo "== Stage 2: package with native aapt (no proot) =="
sh assemble.sh

echo "== Stage 3: apksigner in Termux =="
KS=${KEYSTORE:-}
if [ -z "$KS" ]; then
  for f in "$APK_DIR/puppeteer.keystore" "$HOME/puppeteer.keystore" "$HOME/uq-shell.keystore"; do
    if [ -f "$f" ]; then KS=$f; break; fi
  done
fi
if [ -z "$KS" ] || [ ! -f "$KS" ]; then
  echo "keystore not found (expected apk/puppeteer.keystore, ~/puppeteer.keystore or ~/uq-shell.keystore)"
  exit 1
fi

SIGNER_JAR="$APK_DIR/buildtools/apksigner.jar"
if [ -f "$SIGNER_JAR" ]; then
  java -jar "$SIGNER_JAR" sign --ks "$KS" --ks-pass pass:usqkey --key-pass pass:usqkey --ks-key-alias usq --out Puppeteer.apk build/base.apk
  java -jar "$SIGNER_JAR" verify --verbose Puppeteer.apk
elif command -v apksigner >/dev/null 2>&1; then
  apksigner sign --ks "$KS" --ks-pass pass:usqkey --key-pass pass:usqkey --ks-key-alias usq --out Puppeteer.apk build/base.apk
  apksigner verify --verbose Puppeteer.apk
else
  echo "apksigner not found (expected apk/buildtools/apksigner.jar or Termux package 'apksigner')"
  exit 1
fi

# Update local .uq cache for puppet buildpush
mkdir -p "$HOME/.uq"
cp build/apkroot/assets/script-api.jar "$HOME/.uq/api.jar"

if [ -d /storage/emulated/0/Download ]; then
  cp Puppeteer.apk /storage/emulated/0/Download/Puppeteer.apk
fi
echo "== BUILD COMPLETE: Puppeteer.apk is ready in $APK_DIR and Downloads =="
ls -lh Puppeteer.apk /storage/emulated/0/Download/Puppeteer.apk 2>/dev/null || true
