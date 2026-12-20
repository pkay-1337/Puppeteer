# Puppeteer System Developer & Engineering Guide

Puppeteer is a split-plane Android automation and mindful focus runtime. It consists of:
1. **Host Application (`apk/`)**: A persistent Android foreground service (`com.usq.shell`) exposing privileged system capabilities, floating overlays, an on-device VPN blackhole, hardware grayscale, and an embedded HTTP REST control server at `127.0.0.1:7823`.
2. **Dynamic Script Engine (`examples/*.uq.java`)**: Independent Java scripts compiled on-device into Dalvik bytecode (`.dex`), loaded dynamically into sandboxed `DexClassLoader` instances, and controlled via the `puppet` CLI in Termux.

---

## 1. Script Development Guide (`*.uq.java`)

All custom automations, focus daemons, and system interceptors are written as single-file Java scripts located in [`examples/`](file:///home/pk/Apps/Puppeteer/examples/).

### Crucial Language Constraints
> [!CAUTION]
> **No Lambdas or Method References!**
> The on-device compilation toolchain uses Dalvik `dx.jar`, which does **not** desugar `invokedynamic`. 
> - **Do NOT use**: `() -> { ... }`, `list.forEach(...)`, `Class::method`.
> - **Always use**: Standard anonymous inner classes (e.g. `new Runnable() { public void run() { ... } }`, `new Comparator<T>() { public int compare(...) { ... } }`).
> - Keep source target compatibility to Java 8 (`-source 8 -target 8`).

### Script Architecture & Skeleton
Every script must contain a class extending `uq.script.UqScript`:

```java
package uq.script;

import android.os.Bundle;
import java.util.Map;
import java.util.List;

public class MyDaemon extends UqScript {

    @Override
    public void main(ScriptApi api, Bundle args) throws Exception {
        api.log("MyDaemon started with ID: " + api.id());

        // Background loop pattern
        while (!api.stopRequested()) {
            // Do periodic work...

            try {
                Thread.sleep(1000);
            } catch (InterruptedException e) {
                break; // Graceful exit on interrupt
            }
        }
        api.log("MyDaemon exiting cleanly.");
    }

    @Override
    public void onStop() {
        // Called when a stop request has been initiated
    }

    @Override
    public void onTick(String scheduleId) {
        // Called when an interval or cron tick fires for a resident script
    }

    @Override
    public ScriptSchema schema() {
        // Optional: Expose dynamic schema for StartActivity UI
        return null;
    }

    @Override
    public void onConfigChanged(Bundle newArgs) {
        // Called live when parameters are adjusted in StartActivity
    }
}
```

### Core `ScriptApi` Capabilities
The `api` facade provides access to device systems:

| Capability Group | Key Methods | Description |
| :--- | :--- | :--- |
| **Lifecycle & Logging** | `api.id()`, `api.args()`, `api.log(msg)`, `api.toast(txt)`, `api.vibrate(ms)`, `api.stop()`, `api.stopRequested()` | Process identity, rotating log storage (`files/logs/<id>.log`), haptics, and cooperative termination. |
| **State Bus (Inter-Script)** | `api.busSet(key, val)`, `api.busGet(key)`, `api.busGetLong(key, def)`, `api.busGetBool(key, def)` | Shared in-memory event bus. Used by scripts (e.g. `blocker` publishes remaining daily budget for `intent_session` to read). |
| **App Usage Telemetry** | `api.hasUsagePermission()`, `api.usageToday()`, `api.usage24h()`, `api.topPackagesToday(n)`, `api.appLabel(pkg)` | Queries `UsageStatsManager` for foreground duration and last active package. |
| **System Overlays & HUDs** | `api.hasOverlayPermission()`, `api.overlayCard(lines)`, `api.updateOverlayCard(handle, lines)`, `api.overlayView(view, x, y, w, h)`, `api.removeOverlay(handle)`, `api.cleanup()` | Spawns draggable floating translucent cards, countdown timers, or interactive widgets (`SYSTEM_ALERT_WINDOW`). |
| **Network Firewall** | `api.isFirewallPrepared()`, `api.blockInternet(seconds)`, `api.blockAppsInternet(packages, seconds)`, `api.restoreInternet()` | Activates `UqVpnService` to blackhole routing per package or system-wide without touching Termux or port 8022. |
| **Hardware Grayscale** | `api.hasWriteSecureSettings()`, `api.setGrayscale(true/false)`, `api.isGrayscale()` | Flips hardware display daltonizer between full color and monochrome mode. |
| **Scheduler** | `api.cron(expr, id, persist)`, `api.every(ms, id, persist)`, `api.unschedule(id)` | Schedules background cron jobs or interval heartbeats. |
| **File I/O & Networking** | `api.read(path)`, `api.write(path, txt)`, `api.httpGet(url)`, `api.httpPost(url, body)` | Sandboxed file system operations and HTTP client. |

### Compiling and Deploying Scripts
From Termux on the phone:
```bash
# Push and compile .java into Dalvik bytecode, then launch immediately:
puppet buildpush examples/my_script.uq.java --name "My Script" --resident --autostart

# Pass runtime JSON arguments:
puppet buildpush examples/my_script.uq.java --args '{"threshold_mins":15}'

# Inspect runtime logs:
puppet logs my_script 50
```

---

## 2. Modifying the Host APK (`apk/`)

When adding new hardware integrations, Android system listeners, or updating the UI, modifications belong in [`apk/`](file:///home/pk/Apps/Puppeteer/apk/).

### Source Code Map
```
apk/
├── AndroidManifest.xml        ← Permissions, services, broadcast receivers, and app identity
├── build_all.sh               ← 3-stage on-device build pipeline (native Termux, no proot)
├── build.sh                   ← Stage 1: javac + script-api.jar + dx.jar
├── assemble.sh                ← Stage 2: native aapt packaging against framework-res.apk
├── buildtools/                ← ARM64 (aarch64) Android 16 build inputs kept in-repo
│   ├── aapt                   ← Termux-native aapt (16.0.0_r4) + lib/ runtime libs
│   ├── android.jar            ← Android SDK class stubs (~/usq/android.jar copy)
│   ├── dx.jar                 ← Dalvik dexer (must stay chmod 444 on Android 16)
│   ├── framework-res.apk      ← Framework resource table from the device
│   └── apksigner.jar          ← APK signer (v0.9, runs with Termux openjdk-17)
└── src/
    ├── com/usq/shell/
    │   ├── StartActivity.java ← Management UI: permission cards, active scripts, config schema editor, log viewer
    │   ├── ScriptService.java ← Android Foreground Service managing resident scripts, wakelocks, and state
    │   ├── ScriptRunner.java  ← Dynamic DexClassLoader manager, thread pools, and script lifecycle runner
    │   ├── HttpControl.java   ← NanoHTTPD REST control plane listening on 127.0.0.1:7823
    │   ├── UqVpnService.java  ← Local TUN blackhole firewall with bypass rules for Termux (SSH :8022)
    │   ├── Scheduler.java     ← AlarmManager cron and interval dispatcher
    │   ├── BootReceiver.java  ← Auto-starts resident daemons upon device reboot
    │   └── AlarmReceiver.java ← Receives AlarmManager triggers
    └── uq/script/
        ├── ScriptApi.java     ← Main API facade exposed to scripts (exported to script-api.jar)
        ├── ScriptSchema.java  ← Declarative parameter types (String, Int, Boolean, AppMap)
        ├── UqScript.java      ← Base class for dynamic scripts
        └── Logger.java        ← File logger with 256 KB rotation per script
```

### Guide: Adding a New System API
To expose a new Android system capability to dynamic scripts:
1. **Declare Permissions**: Add required permissions to [`apk/AndroidManifest.xml`](file:///home/pk/Apps/Puppeteer/apk/AndroidManifest.xml) and add the grant command to [`release/setup_permissions.sh`](file:///home/pk/Apps/Puppeteer/release/setup_permissions.sh).
2. **Implement in Host Service**: If it requires application context or background services, implement the logic in [`apk/src/com/usq/shell/ScriptService.java`](file:///home/pk/Apps/Puppeteer/apk/src/com/usq/shell/ScriptService.java) or [`apk/src/uq/script/ScriptApi.java`](file:///home/pk/Apps/Puppeteer/apk/src/uq/script/ScriptApi.java).
3. **Expose on `ScriptApi`**: Add public methods to [`apk/src/uq/script/ScriptApi.java`](file:///home/pk/Apps/Puppeteer/apk/src/uq/script/ScriptApi.java).
4. **Regenerate `script-api.jar`**:
   The scripts compile against `script-api.jar`. When `ScriptApi` is modified, recompile the jar or rebuild the APK so `~/.uq/api.jar` stays updated.

---

## 3. Building & Installing the Host APK (Android 16 / LineageOS 23.2)

### Method A: Build from Source on Device (Termux, no proot)
On Android 16 the APK builds fully on-device with native Termux tools; **proot/Ubuntu rootfs is neither required nor installed**. All toolchain inputs are vendored in [`apk/buildtools/`](file:///home/pk/Apps/Puppeteer/apk/buildtools/):
- **`aapt` + `lib/`** — Termux-native ARM64 `aapt` 16.0.0_r4 with bionic runtime libs (`libc++_shared`, `libfmt`, `libzopfli`, `libpng16`, `libexpat`, `libz`); `assemble.sh` invokes it with `LD_LIBRARY_PATH=buildtools/lib`.
- **`android.jar`** — Android SDK stubs (copy of `~/usq/android.jar`, 171 MB).
- **`dx.jar`** — Dalvik dexer (1.4 MB); **must be read-only (`chmod 444`)**.
- **`framework-res.apk`** — device framework resources (copied from `/system/framework/framework-res.apk`, 37 MB).
- **`apksigner.jar`** — `apksigner` 0.9 (Termux package 37.0.0); runs on existing `openjdk-17` via `java -jar`, so `openjdk-21` is not needed.
- **`apk/buildtools/` is local-only** (git-ignored, ~214 MB, mostly `android.jar`); copy it separately when syncing checkouts (it is already present in `/home/pk/Apps/Puppeteer/apk/buildtools/` and `~/Puppeteer/apk/buildtools/` on the phone).

**Prerequisites on phone**
- Termux packages: `openjdk-17` (`javac`, `java`, `jar`), `bash`; `openjdk-21` is **not** required.
- Signing keystore outside git: `~/puppeteer.keystore` or legacy `~/uq-shell.keystore` (alias `usq`, password `usqkey`). Never copy the keystore into the repo.
- If `buildtools/` is ever absent: `pkg install aapt apksigner` (then `java -jar` is replaced by system `apksigner`); `build.sh` also falls back to `~/usq/android.jar`, `~/dxx/.../dx.jar`, `$PREFIX/share/dex/dx.jar`, `~/.uq/dx.jar`.

**Build and install**
```bash
# On the phone (Termux):
cd ~/Puppeteer/apk          # local checkout: /home/pk/Apps/Puppeteer/apk
bash build_all.sh
# Output on phone:
#   ~/Puppeteer/apk/Puppeteer.apk
#   /storage/emulated/0/Download/Puppeteer.apk

# From the PC over adb (pull the phone build, then install):
adb pull /storage/emulated/0/Download/Puppeteer.apk /tmp/Puppeteer.apk
adb install -r /tmp/Puppeteer.apk
```
- **Stage 1 (`build.sh`)**: `javac -source 8 -target 8` against `buildtools/android.jar`, builds `script-api.jar` + docs, then runs `dx` via `dalvikvm -Xmx256m -cp buildtools/dx.jar`. It auto-runs `chmod 444` on a writable `dx.jar` because **Android 16 ART aborts** with `SecurityException: Writable dex file '...dx.jar' is not allowed` (previously observed as `DX FAILED` / exit 134). Any `.dex`/jar loaded by ART must stay non-writable.
- **Stage 2 (`assemble.sh`)**: copies `framework-res.apk` into `build/framework-res.apk`, runs native `aapt package -f -M AndroidManifest.xml -I build/framework-res.apk -F build/base.apk`, then `aapt add` for `classes.dex` and `assets/**`.
- **Stage 3 (`build_all.sh`)**: updates `~/.uq/api.jar` from `build/apkroot/assets/script-api.jar`, signs `build/base.apk` with `buildtools/apksigner.jar` → `apk/Puppeteer.apk`, copies to `/storage/emulated/0/Download/Puppeteer.apk`, and runs `apksigner verify --verbose`. Tested on LineageOS 23.2/Android 16: 97 KB APK, **v2=true, v3=true** (v1=false).
- **Android 16 caveats**: keep `minSdkVersion 26` / `targetSdkVersion 28` unless deliberately migrating FGS types, storage, and notification permissions; use the **same keystore** so `adb install -r` upgrades in place (changing keys requires uninstall, losing app data/scripts and requiring permissions regrant). Built APKs are inside the repo (`apk/Puppeteer.apk`, `apk/build/`); no `ubuntu22-fs`, `start-ubuntu22.sh`, `.build-uq`, or external proot staging is used.

### Method B: Install Pre-Built Binary via ADB
A signed production APK is pre-compiled and maintained in [`release/Puppeteer-v0.7.0.apk`](file:///home/pk/Apps/Puppeteer/release/Puppeteer-v0.7.0.apk).

1. **Install APK**:
   ```bash
   adb install -r release/Puppeteer-v0.7.0.apk
   ```
2. **Grant System Permissions**:
   ```bash
   bash release/setup_permissions.sh
   ```
   This grants:
   - Battery Doze whitelist (`dumpsys deviceidle whitelist +com.usq.shell`)
   - `WRITE_SECURE_SETTINGS` (Grayscale control)
   - `READ_LOGS`
   - AppOps: `SYSTEM_ALERT_WINDOW`, `GET_USAGE_STATS`, `WRITE_SETTINGS`, `MANAGE_EXTERNAL_STORAGE`
   - DND Policy: `cmd notification allow_dnd com.usq.shell`
   - Location, Sensors, Media, and Notification permissions
3. **Launch the Application**:
   ```bash
   adb shell am start -n com.usq.shell/.StartActivity
   ```

---

## 4. Root Access on Android 16 (KernelSU-Next + SUSFS)

### Platform and Manager setup
- Device: Redmi Note 10 Pro (`sweetin`), LineageOS 23.2 (Android 16), DVSTRG kernel v23.2 (`4.14.357-openela-dvstrg-kns-g7a173ea96171`) with built-in **KernelSU-Next v3.2.0 (legacy/manual-hook build, `CONFIG_KSU_SUSFS`)**.
- Manager: `com.rifsxd.ksunext` v3.2.0 (33129); launch with `adb shell am start -n com.rifsxd.ksunext/.ui.MainActivity`.
- **There is no automatic `su` prompt dialog in v3.2.0**: grant manually in Manager → **Superuser** tab → tap target app (`com.usq.shell`, UID `10162`) → toggle **Superuser** on. (On the 1080×2400 UI the switch is near bounds `[893,496][1036,628]`.) Granting writes kernel logs:
  - `KernelSU: set root profile, key: com.usq.shell, uid: 10162, gid: 0, context: u:r:ksu:s0`
  - `KernelSU: save allow list, name: com.usq.shell uid :10162, allow: 1`
- Revocation is the same toggle off; it records `allow: 0` for that package while keeping other allowlisted packages untouched.

### SUSFS process caveat (why root can appear broken)
The kernel's `fs/exec.c`, `fs/stat.c`, and `fs/open.c` sucompat hooks (`ksu_handle_execveat_sucompat`, `ksu_handle_stat`, `ksu_handle_faccessat`) are guarded by `CONFIG_KSU_SUSFS` and **skip when `susfs_is_current_proc_umounted()` is true**. A process started before its root grant stays marked umounted, so `/system/bin/su` calls fail (`EACCES`/`ENOENT` or "inaccessible or not found") even though the allowlist says `allow: 1`.

**Fix:** after granting (or revoking) root for an app, **force-stop and relaunch that app's process** so SUSFS picks up the new profile:
```bash
adb shell 'am force-stop com.usq.shell; sleep 1; am start -n com.usq.shell/.StartActivity'
```
- For Termux, kill all Termux processes/sessions and reopen (or reboot) after toggling.
- On the relaunched process, invoking `su` works; kernel log confirms `KernelSU: do_execveat_common su found`.

### Verified root results from a dynamic script
```java
Process p = new ProcessBuilder("/system/bin/su", "-c", "id; uname -r")
        .redirectErrorStream(true).start();
```
Observed from `com.usq.shell` after force-stop/relaunch:
- `uid=0(root) gid=0(root) groups=0(root) context=u:r:ksu:s0`
- `uname -r`: `4.14.357-openela-dvstrg-kns-g7a173ea96171`
- `/data/adb/ksu/bin` contains `bootctl`, `busybox`, `ksud`, `magiskboot`, `resetprop`.
- Note: `ksud debug mark` is not implemented for the manual-hook build (`this supercalls is not implemented for manual hook`); do not use it for testing/diagnosis.

### Security warning
`HttpControl` on `127.0.0.1:7823` has **no authentication**. Once `com.usq.shell` is allowlisted for root, any app on the device with INTERNET permission can `POST /load` arbitrary dex code and gain root execution via Puppeteer. Keep the KernelSU-Next allowlist minimal, revoke temporary debug grants (e.g. Termux) immediately, and never expose port 7823 beyond loopback.

---

## 5. Git & Sync Workflow

The repository is hosted at `git@github.com:pkay-1337/Puppeteer.git`.

### Termux on Phone
- Working directory: `~/Apps/Puppeteer`.
- Migrating a legacy checkout: `mkdir -p ~/Apps && mv ~/uq-shell ~/Apps/Puppeteer && rm -f ~/Puppeteer`.
- Authenticated via SSH key at `~/.ssh/id_ed25519`.
- Commit and push changes directly from phone:
  ```bash
  cd ~/Apps/Puppeteer
  git add -A
  git commit -m "feat: Add new focus automation script"
  git push origin main
  ```

### Workstation / PC
- Working directory: `/home/pk/Apps/Puppeteer`.
- Keep in sync with phone changes:
  ```bash
  cd /home/pk/Apps/Puppeteer
  git pull origin main
  ```

---

## 6. Control CLI (`puppet`) Reference

The `puppet` CLI script ([`tools/puppet`](file:///home/pk/Apps/Puppeteer/tools/puppet)) is installed into Termux's `$PREFIX/bin/puppet`.

```
puppet status                       # Show system status, uptime, running scripts & daemons
puppet list                         # Detailed JSON dump of installed scripts
puppet buildpush <FILE.java> [args] # Compile in Termux (javac+dx), push bytecode, and start
puppet push <FILE.dex> [args]       # Push raw compiled .dex bytecode
puppet start <ID>                   # Start installed script
puppet stop <ID>                    # Stop running script gracefully
puppet remove <ID>                  # Unregister and delete script from registry
puppet logs <ID> [lines]            # Tail script log file
puppet api                          # Pull fresh script-api.jar from host app to ~/.uq/api.jar
puppet docs [PAGE]                  # Read embedded documentation
```
