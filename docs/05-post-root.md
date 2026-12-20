# 05. Post-root customization

Optional polish once the device is rooted, debloated and keystone-fixed: a rebuilt home screen, a consolidated settings app, boot logo and labels.

## 0. One-shot setup (after a reflash)

[`../scripts/setup-all.ps1`](../scripts/setup-all.ps1) re-applies everything in this page on a freshly rooted device, in order: debloat, launcher + Hub (and set HOME), the `hy300tweaks` Magisk module (it builds `wifilock.jar` from `HoldWifiLock.java` when a JDK and the Android SDK are present), labels/timezone/OTA rows, the 32-bit apps downloaded from their official releases (SmartTube, Material Files, Aurora Store, PhairPlay), the launcher theme ([`../assets/theme/config.json`](../assets/theme/config.json)), and the boot logo + boot animation rendered from `assets/logo.png`. It then reboots and prints a verification. Each step can be skipped (`-Skip logo,apps`), and the device-side parts live in [`../scripts/device/`](../scripts/device) as plain shell scripts.

```powershell
.\scripts\setup-all.ps1 -LauncherApk <path>\app-release.apk -WallpaperDir <path>\cleanyourtv\themes\nature-calm\wallpapers
```

Still manual afterwards: the Wi-Fi password, the keystone calibration ([03-keystone-display.md](03-keystone-display.md)), Private DNS, and granting root to the Hub on first use.

## 1. Custom home screen (launcher)

The home screen is a patch on top of [Gathin23/cleanyourtv](https://github.com/Gathin23/cleanyourtv) (`com.gathin.tvhome`, MIT). The patch and the modified files are in [`../launcher-mods`](../launcher-mods). It adds:

- **Weather** - keyless [Open-Meteo](https://open-meteo.com) (new `Weather.java`, needs the `INTERNET` permission; location in `strings.xml`, Budapest by default; refreshes every 30 minutes).
- **Second clock** - a home-country time zone (`vnClock`, `setTimeZone("Asia/Ho_Chi_Minh")`).
- **Lunar date** - Vietnamese lunisolar date and sexagenary year (built in; enabled via `lunar_date=true`, with the Can-Chi year on its own line).
- **Photo-frame screensaver** - `ClockScene.java` rewritten into a wallpaper slideshow (22-second cross-fade). Enabled via `clock_wallpaper=true` + `home_idle_clock_minutes=10`; shared by the system `ClockDream` and the home idle `ClockActivity`.
- **Three-column header** - Time / Date / Status, top-aligned, with the top-right buttons pinned to the top.

Apply it (see [`../launcher-mods/README.md`](../launcher-mods/README.md)): clone cleanyourtv, apply `hy300-home.patch` (or copy the files from `launcher-mods/src/`), then `JAVA_HOME=<jdk-22> sh ./gradlew assembleRelease` and `adb install -r app-release.apk`.

> Build note: on Windows, `cmd.exe /c gradlew.bat ...` does nothing here; use `sh ./gradlew assembleRelease`. The release build is debug-signed, so `adb install -r` overwrites cleanly.

### Screensaver behaviour on this firmware

`ClockDream` is already wired as the system screensaver (`settings secure screensaver_components=com.gathin.tvhome/.ClockDream`) and runs via `cmd dreams start-dreaming` (needs `su`). But the firmware's idle path just **powers the panel off**, and the Settings "Start now" button is broken (it sleeps instead of dreaming). Exiting a dream also blanks the panel; bring it back with `input keyevent KEYCODE_WAKEUP`. The launcher's own idle-clock (`home_idle_clock_minutes`) is the reliable path.

## 2. Hub app

[`../hub-app`](../hub-app) is `com.hy300.hub` ("Máy chiếu"): a single-screen launcher of tiles (Lucide-style icons) that consolidates the fragmented vendor settings - projector adjustment / keystone, casting, Wi-Fi, developer options, info. Non-exported targets are launched with a `su -c am start` fallback (grant the Hub root in Magisk once); `pkg` tiles need `QUERY_ALL_PACKAGES` to resolve on Android 11+. The casting tile opens the custom receiver (PhairPlay) rather than the stock cast page, which pushes a third-party app. Build with its own Gradle wrapper (`assembleDebug`).

The Hub also carries its own dark-Material **About screen** (`AboutActivity`) that replaces MagcubicOS's harsh blue one: the same device info in rounded cards, read from system properties and standard APIs, with no software-update rows. It is the first step of moving the user-facing settings onto a consistent Material surface (the vendor projector/keystone screens have no Android equivalent and stay as they are; generic ones like Wi-Fi/Bluetooth can deep-link to Android's own Material settings).

<p align="center">
<img src="../assets/screenshots/hub-app.png" width="420" alt="Hub tiles">
<img src="../assets/screenshots/hub-about.png" width="420" alt="Hub Material About screen">
</p>

### Hiding the OTA update rows (no app patching)

MagcubicOS's About screen shows two update rows ("software update" and "online update") that launch the already-removed `com.htc.htcotaupdate` / `com.softwinner.update`. Rather than repackage the system settings app, hide them through its own config: the launcher reads `/oem/shortcuts.config` (a writable vfat, preferred over `/system/shortcuts.config`) as JSON, and each About row's visibility is a boolean there. Set `"updateFirmware": false` and `"onlineUpdate": false` (keep a `.bak`), then `am force-stop com.htc.magcubicos` to reload. The same file also filters apps from the launcher and the app manager.

### Dark-theming the vendor settings (no overlay, no repackage)

MagcubicOS's settings screens are a harsh royal blue. That blue is not a color resource an overlay could change: every screen extends `BaseActivity`, whose `setWallPaper()` draws one shared bitmap, `MyApplication.mainDrawable`, behind the content. `MyApplication` loads that bitmap at process start from `/data/user_de/0/com.htc.magcubicos/files/.wallpaper/background_main.png`. So dropping a dark 1280x720 PNG there recolors the entire vendor settings UI to a dark surface at once, with no RRO, no app repackaging and no re-signing (which would be unsafe on a platform-signed system app). [`../scripts/make-dark-wallpaper.py`](../scripts/make-dark-wallpaper.py) generates the image (standard library only) and prints the install commands; own it by the `com.htc.magcubicos` uid and `restorecon` it. The custom launcher is unaffected (it draws its own background). The separate `com.hysd.vafocus` keystone/focus screens have their own background and are not covered by this.

The focused tile's blue accent (`color/color_focus` = `#4684f3`) is a compiled resource and cannot be recolored: MagcubicOS declares no `<overlayable>`, so a fabricated RRO is refused at commit and a debug-signed overlay APK cannot target it; and the app is platform-signed with `sharedUserId=android.uid.system`, so a repackaged copy will not reinstall. The dark background is changeable only because it is a runtime bitmap file, not a compiled resource.

Two gotchas to make it stick: on a cold boot `MainActivity.setDefaultBackgroundById()` overwrites the shared bitmap with the stock blue unless the "user changed the wallpaper" flag is set, so set the `selectwallpaperlocal` int in `data.xml` (the `shared_prefs/data.xml` under `/data/user_de/0/com.htc.magcubicos/`) to any value `!= -1`; and the launcher can re-save the current wallpaper over `background_main.png`, so keep a copy. A read-only ghost remains: the vendor app-manager (`AppsManagerActivity`) lists every system package even when disabled, and it does not honour the `managerFilterApps` filter, so a disabled fake Play Store still *shows* there (dead: `enabled=0`, `installed=false`, cannot launch or install). Only removing the package from `/product` makes it disappear from that list, which needs a cooked firmware image, not a systemless tweak.

### Keeping the debloat applied

The stock `/product` ships the BadBox family (fake Play Store `com.android.vending`/Tubesky, dropper `com.htc.storeos`, OTA reinstaller `com.htc.htcotaupdate`) plus bloat, and a firmware update or factory reset re-enables them. `/product` is read-only, so they cannot be deleted; `pm uninstall --user 0 <pkg>` disables them per user (reversible with `cmd package install-existing <pkg>`) and that state persists in `/data`. Block (5) of the [hy300tweaks](../magisk-module/hy300tweaks) `service.sh` re-applies the full list on every boot so they stay gone. (A post-fs-data bind-mask that makes `PackageManager` never register them would be cleaner, but did not take on this Magisk setup; the real fix is a cooked image.)

## 3. Force the custom launcher as HOME

The firmware **hard-forces `com.htc.magcubicos` as HOME** at boot (it ignores preferred activity, the HOME role, `persist.sys.homePackage`, and `pm disable`). Bring the custom launcher forward from the Magisk module in [`../magisk-module/hy300tweaks`](../magisk-module/hy300tweaks): its `service.sh` waits for `sys.boot_completed` then `am start`s the launcher (a short ~3-second flash of magcubicos is accepted).

## 4. Labels, timezone, boot logo

- **Model / names / timezone:** edit `/oem/customer.prop` (a writable vfat; keep a `.bak`): change `HY300Plus` to your name and set the timezone. (`persist.sys.tpryauto` also lives here.)
- **Boot logo:** replace `bootlogo.bmp` (1280x720, 24-bit) inside the `bootloader_a` FAT, and/or drop a `bootanimation.zip` into `/oem/media/`. Back up the stock BMPs first. The custom logo used here is [`../assets/logo.png`](../assets/logo.png).

## 5. Recommended apps (32-bit)

This SoC is 32-bit (`armeabi-v7a`); 64-bit-only APKs and the Play-certified YouTube TV will not install. Use:

- **[Aurora Store](https://f-droid.org/packages/com.aurora.store/)** - anonymous Play downloads (no Google account).
- **[SmartTube](https://github.com/yuliskov/SmartTube)** - ad-free YouTube; pick an AVC (H.264) <= 1080p preset to dodge slow VP9/AV1 software decode.
- **[Material Files](https://github.com/zhanghai/MaterialFiles)** - light FOSS file manager (replaces the adware stock / ES explorer).
- **Screen mirroring receiver** - if the stock AirPlay (`com.mphotool.airplay`) stays broken. Prefer a free, ad-free one: [PhairPlay](https://github.com/mazer666/PhairPlay) (AirPlay 2 / Miracast / DLNA; its APK ships `armeabi-v7a`, so it runs on this 32-bit SoC) or [iMirror](https://github.com/prat3ik/iMirror) (AirPlay only, more mature). Avoid AirScreen: it gates use behind a Pro-registration nag. For YouTube, do not cast at all; YouTube only casts to certified receivers, so watch it natively with SmartTube and its "Link with TV code" remote.

## 6. Screen mirroring (AirPlay) and the cast aspect fix

[PhairPlay](https://github.com/mazer666/PhairPlay) runs as a headless receiver; it is started at boot from the [hy300tweaks module](../magisk-module/hy300tweaks) (`service.sh`) so AirPlay is always available without opening the app.

<img src="../assets/screenshots/phairplay-receiver.png" width="560" alt="PhairPlay receiver, ready for connections">

One catch is specific to this SoC: an iPhone mirror came out **stretched horizontally**. The cause is the Allwinner hardware decoder, which scales a 1080-tall source down toward the 720p panel with unequal horizontal/vertical ratios and then reports a distorted crop rectangle (e.g. `484x712` for a true `498x1080` stream); PhairPlay trusted that crop and rendered the wrong aspect. The fix is a one-line change so the receiver keeps the true SPS-parsed size instead of the decoder's crop. Upstream PhairPlay has since shipped it (v1.0.0-alpha.8: "reject a picture that the decoder scaled down and reported as a crop"), so the official release no longer needs a local patch. Full diagnosis and the build recipe (apktool, local only, not redistributed) are in [`../scripts/phairplay-aspect-fix.md`](../scripts/phairplay-aspect-fix.md). The vendor HDMI-in aspect control, a separate lever, is in [`../scripts/SetAspect.java`](../scripts/SetAspect.java).

### Intermittent self-disconnects (Wi-Fi power save)

Casts also dropped at random and had to be re-started. The receiver's decode path is robust (it drops frames and resyncs rather than tearing down), so the drop comes from the data socket closing, i.e. the sender giving up. The cause is Wi-Fi power save: the **AIC8800** chip has `ps_on=Y` (and the module parameter is read-only at runtime, built into the kernel), while the receiver holds only an mDNS multicast lock, so during a stream the radio can nap and lose packets. The fix is to keep Wi-Fi awake: `cmd wifi force-low-latency-mode enabled` plus a `WIFI_MODE_FULL_LOW_LATENCY` lock while a sender is connected. [`../scripts/HoldWifiLock.java`](../scripts/HoldWifiLock.java) acquires that lock from a small root daemon (it gets a system `Context` via `ActivityThread`, so it needs no app). The daemon is an `app_process` that loads the framework, about **34 MB of private RAM** on this 1 GB device, so the [hy300tweaks module](../magisk-module/hy300tweaks) does not keep it up all the time: it sets the low-latency mode at boot, then every 5 s checks for an `ESTABLISHED` TCP connection owned by the PhairPlay uid (`/proc/net/tcp{,6}`), starts the daemon when one appears and stops it about 30 s after the last one closes (the grace rides out a sender that reopens its data connection). Verified by holding a TCP connection to the AirPlay port 7000 from a PC: the daemon came up within one poll, survived 15 s after the close, and was gone 45 s after. A cleaner long-term fix is for the receiver app to hold the lock itself during a mirror session.

## 7. Memory footprint

Measured on this unit (960 MB RAM) a minute after boot, at the home screen, `MemAvailable` in `/proc/meminfo`:

| State | MemAvailable |
|---|---|
| Debloated, Wi-Fi lock daemon always on, vendor launcher resident | 359 MB |
| hy300tweaks v1.1: lock only while casting, `com.htc.hyk_test` removed, vendor launcher stopped after boot | 420 MB |

The vendor launcher (`com.htc.magcubicos`) is the framework's forced HOME, so it stays resident behind the custom launcher; the module `am kill`s it once the custom launcher is on top (keystone runs in `com.hysd.vafocus`, which is unaffected). Pressing HOME or opening the vendor settings starts it again.

## 8. zram

Already enabled by the firmware (low-RAM device).
