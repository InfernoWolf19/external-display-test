# Backport27 Persistent Project & Device Safety Rules

These rules apply across all sessions and survive `/compact`.

## Device Context
- Target device: **M2 iPad Pro 11" (`iPadOS 16.0`, `20A8372`)** — irreplaceable firmware with no restore path; preserve TrollStore and Dopamine rootless jailbreak state at all times.
- Active branch: `feat/backport27` (`Backport27/`).
- Strictly read-only: NEVER edit `Backport162/` or switch to/modify `claude/backport162`.

## Allowed On-Device Actions (for Backport27 development & testing)
- **Tweak lifecycle & reloads:** install, reinstall, upgrade, or remove `com.infernowolf19.backport27` via `dpkg`/terminal (and `jb-p1lot` once paired); run `sbreload`, `killall` (e.g. `SpringBoard`, `pointeruid`, `backboardd`, `mediaserverd`, `Preferences`), and **Dopamine userspace reboots** (`jbctl` / `jb-p1lot` userspace restart).
- **After every userspace reboot:** explicitly notify the user if the iPad needs their passcode entered before continuing UI/unlock tests.
- **Daemon injection:** `Backport27BBD`, `Backport27PTR`, and `Backport27AUD` are allowed and **must be tested thoroughly** (verify load, no crash loop, clean `.ips` check, kill switches work).
- **Filesystem access:** **read-only** for anything already on the iPad (logs, `.ips` crash reports, prefs plists, caches, dumps), **except** installing/removing `com.infernowolf19.backport27` (and writing/removing `/var/jb/tmp/Backport27.*` test artifacts / kill switches and `/var/jb/tmp/bp27_test.deb`).
- **UI actions (via `jb-p1lot` once paired):** any UI actions, gestures, app launches, Control Center toggles, and Settings toggles explicitly affected by `Backport27` (`Multitasking & Gestures`, `Home Screen & Multitasking`, `Backport27` prefs pane, window resize/drag/traffic lights/menu bar/switcher).

## Hard-Forbidden On-Device Actions
- **No full/hardware reboots or power commands** (`reboot`, `shutdown`, `halt`) — only `sbreload`, `killall`, or userspace-only reboot so the jailbreak is never dropped.
- **No system/root filesystem writes** outside `/var/jb/tmp/Backport27*` and `dpkg` managing `com.infernowolf19.backport27`. Never remount `/`, never touch `/System`, `/private/preboot`, `nvram`, TrollStore, Dopamine core files, Sileo, or unrelated packages/tweaks.
- **Never disable `BootGuard`:** never create `/var/jb/tmp/Backport27.noguard` and never remove `Backport27Core.dylib` isolation (zero `Backport27Core.plist` in `.deb`).
- **Never touch personal data or destructive Settings menus** (photos, messages, keychain, accounts, Reset/Erase/Software Update).
- **No infinite crash loops:** if `Backport27.tripped` appears or SpringBoard/a daemon crashes twice consecutively, auto-disarm with `touch /var/jb/tmp/Backport27.off.all && sbreload`, collect logs/crash reports, and stop to fix the root cause.

## Build & Verification Rules
- Always keep `Backport27/.gitignore` intact (never commit `.theos/`, `packages/`, `*.deb`, `*.dSYM/`, `.DS_Store`).
- Always verify every `.deb` layout (`7` filtered dylib+plist pairs, `Backport27Prefs.bundle`, `var/jb/usr/lib/Backport27/Backport27Core.dylib`, zero `Backport27Core.plist`).
- Never claim something works on-device until actually verified on the iPad.
