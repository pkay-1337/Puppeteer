#!/data/data/com.termux/files/usr/bin/sh
# Puppeteer build, stage 1 — runs inside Termux: javac + script-api.jar + dx.
# (Stage 2 — aapt packaging — see apk/assemble.sh.
#  Stage 3 — apksigner — see apk/build_all.sh.)
set -e
APK_DIR=$(cd "$(dirname "$0")" && pwd)
cd "$APK_DIR"

AJ=${ANDROID_JAR:-}
if [ -z "$AJ" ]; then
  for f in "$APK_DIR/buildtools/android.jar" "$HOME/usq/android.jar" "$HOME/.uq/android.jar"; do
    if [ -f "$f" ]; then AJ=$f; break; fi
  done
fi
if [ -z "$AJ" ] || [ ! -f "$AJ" ]; then
  echo "android.jar not found (checked apk/buildtools/, ~/usq/, ~/.uq/)"
  exit 1
fi

DXJ=${DX_JAR:-}
if [ -z "$DXJ" ]; then
  for f in "$APK_DIR/buildtools/dx.jar" \
           "$HOME/dxx/data/data/com.termux/files/usr/share/dex/dx.jar" \
           "${PREFIX:-/data/data/com.termux/files/usr}/share/dex/dx.jar" \
           "$HOME/.uq/dx.jar"; do
    if [ -f "$f" ]; then DXJ=$f; break; fi
  done
fi
if [ -z "$DXJ" ] || [ ! -f "$DXJ" ]; then
  echo "dx.jar not found (checked apk/buildtools/, ~/dxx/, \$PREFIX/share/dex/, ~/.uq/)"
  exit 1
fi

# Android 16 ART rejects writable dex files ("Writable dex file ... is not allowed").
if [ -w "$DXJ" ]; then
  chmod 444 "$DXJ" 2>/dev/null || true
fi
if [ -w "$DXJ" ]; then
  echo "dx.jar is writable; run: chmod 444 $DXJ"
  exit 1
fi

rm -rf build
mkdir -p build/classes build/apkroot/assets

echo "== javac =="
if ! javac -nowarn -source 8 -target 8 -cp "$AJ" -d build/classes \
     $(find src -name '*.java'); then
  echo "JAVAC FAILED"
  exit 1
fi

echo "== script-api.jar =="
jar cf build/apkroot/assets/script-api.jar -C build/classes uq/script

echo "== docs in assets =="
mkdir -p build/apkroot/assets/docs
cp ../docs/*.md build/apkroot/assets/docs/ 2>/dev/null || true

echo "== dx =="
if ! dalvikvm -Xmx256m -cp "$DXJ" dx.dx.command.Main --dex \
     --output=build/apkroot/classes.dex build/classes; then
  echo "DX FAILED"
  exit 1
fi

echo "== stage 1 done =="
ls -la build/apkroot build/apkroot/assets
