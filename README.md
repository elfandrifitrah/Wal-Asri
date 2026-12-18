<div align="center">

<img src="docs/assets/wal-asri-icon.png" alt="Wal-Asri App Icon" width="108" height="108" />

# Wal-Asri: Salah and Khusyuk

**A calm, ultra-lightweight macOS floating pill for Islamic prayer (Salah) reminders and Salah-aware Focus (*Khusyuk*).**

[![macOS 14+](https://img.shields.io/badge/macOS-14%20Sonoma%2B-0f172a?logo=apple&logoColor=white)](https://github.com/elfandrifitrah/Wal-Asri)
[![Universal Binary](https://img.shields.io/badge/Arch-Apple%20Silicon%20%26%20Intel-1e3a8a)](#user-guide-install--run-via-terminal)
[![Swift 6](https://img.shields.io/badge/Swift-6.0-f97316?logo=swift&logoColor=white)](Package.swift)
[![Idle Memory](https://img.shields.io/badge/Idle%20RAM-~17%20MB-15803d)](#performance)
[![Metal GPU](https://img.shields.io/badge/Live%20Earth-Metal%20GPU-2563eb)](#real-time-satellite-earth)
[![Privacy](https://img.shields.io/badge/Tracking-Zero%20%7C%20Offline-0d9488)](docs/PRIVACY_POLICY.md)
[![License: MIT](https://img.shields.io/badge/License-MIT-475569)](LICENSE)

[User Guide](#user-guide-install--run-via-terminal) · [Live Earth](#real-time-satellite-earth) · [Features](#features) · [Performance](#performance) · [Shortcuts](#shortcuts--controls) · [Build from Source](#build--verify-locally)

</div>

---

<p align="center">
  <img src="docs/assets/wal-asri-preview.svg" alt="Wal-Asri Floating Pill, Expanded Schedule, and Prayer-Time Card Preview" width="880" />
</p>

## User Guide: Install & Run via Terminal

Requires **macOS 14 Sonoma or newer** (Universal binary — works natively on Apple Silicon M1–M4 and Intel Macs).

### Step 1 — Open Terminal
Press **`⌘ + Space`**, type **`Terminal`**, and press **`Enter`**.

### Step 2 — Install & Launch (1 Command)
Paste this command into Terminal and press **`Enter`**:

```bash
curl -fsSL https://raw.githubusercontent.com/elfandrifitrah/Wal-Asri/main/install.sh | bash
```

What this does automatically:
1. Downloads and verifies the Universal disk image (`Wal-Asri-1.0.0.dmg`, `2.0 MB`).
2. Installs `Wal-Asri.app` into `/Applications`.
3. Clears the macOS quarantine flag so it opens cleanly without Gatekeeper warnings.
4. Launches **Wal-Asri** automatically.

### Step 3 — Quick First-Launch Setup
On first launch, follow the 3 short setup screens:
1. **Where are you?** — Click **Use my location** or type your city (e.g., *Bekasi*, *Jakarta*, *London*, *Tokyo*).
2. **How should I remind you?** — Pick **Chime** or **Silent glow** and allow notifications.
3. **You're all set!** — Optionally check *"Open Wal-Asri when my Mac starts"* and click **Start using Wal-Asri**.

---

### How to Run, Restart, Update & Uninstall via Terminal

| Goal | Terminal Command |
|---|---|
| **Run / Open Wal-Asri** | `open -a Wal-Asri` |
| **Quit / Stop Wal-Asri** | `pkill -x Wal-Asri` |
| **Restart Wal-Asri** | `pkill -x Wal-Asri; open -a Wal-Asri` |
| **Update to latest version** | `curl -fsSL https://raw.githubusercontent.com/elfandrifitrah/Wal-Asri/main/install.sh \| bash` |
| **Uninstall completely** | `curl -fsSL https://raw.githubusercontent.com/elfandrifitrah/Wal-Asri/main/uninstall.sh \| bash` |

### Other Install Methods

- **Manual DMG download:** Download [`Wal-Asri-1.0.0.dmg`](https://raw.githubusercontent.com/elfandrifitrah/Wal-Asri/main/releases/Wal-Asri-1.0.0.dmg), double-click it, and drag **Wal-Asri** into **Applications**. If macOS Gatekeeper blocks first launch, run:
  ```bash
  xattr -cr /Applications/Wal-Asri.app && open -a Wal-Asri
  ```
- **Build & install from Swift source:**
  ```bash
  curl -fsSL https://raw.githubusercontent.com/elfandrifitrah/Wal-Asri/main/install.sh | bash -s -- --from-source
  ```

---

## Real-Time Satellite Earth

When you expand the floating pill, **Wal-Asri** renders a **live GPU-accelerated 3D Earth** (Apple Metal) centered over your selected city. It tracks the real astronomical Sun position in real time — glowing golden satellite city lights at night, a warm sunrise/sunset terminator sweeping East → West, and sunlit oceans & drifting clouds by day — and releases GPU memory completely the moment you collapse back to the pill.

<div align="center">

| Night (21:50 WIB · Bekasi) | Sunrise (05:38 WIB · Bekasi) | Day (12:00 WIB · Bekasi) |
| :---: | :---: | :---: |
| <img src="docs/assets/earth-night.png" alt="Wal-Asri Satellite Earth at Night over Bekasi" width="230" /> | <img src="docs/assets/earth-sunrise.png" alt="Wal-Asri Satellite Earth at Sunrise over Bekasi" width="230" /> | <img src="docs/assets/earth-day.png" alt="Wal-Asri Satellite Earth at Daytime over Bekasi" width="230" /> |

</div>

---

## Features

| | |
|---|---|
| **Floating Desktop Pill** | Compact deep dark-glass pill that floats across all Spaces and full-screen apps without stealing keyboard focus. Pin it **Always on Top**, **Desktop Wallpaper level**, or hide to the **Menu Bar**. |
| **Live Satellite Earth Backdrop** | GPU Metal 3D globe in the expanded card showing real-time Earth rotation, day/night terminator, glowing night city lights, drifting clouds, and a pulsing beacon on your city — freed automatically when collapsed. |
| **Salah-Aware Focus (*Khusyuk*)** | Plain-language **Focus / Rest** timer with a Core Animation progress ring. Warns if a session overlaps an upcoming Fardhu prayer (offering to trim to prayer time) and auto-pauses when prayer arrives. |
| **100% Offline Prayer Math** | Powered by pinned [Adhan-Swift 1.5.0](https://github.com/batoulapps/adhan-swift). Defaults to **Kemenag RI**, plus MUIS, JAKIM, MWL, ISNA, Umm al-Qura, Egyptian, Karachi, Turkey, Dubai, high-latitude rules, Friday **Jumu'ah** early reminder, optional Imsak/Sunrise/Dhuha, and ±30 min offsets. |
| **Clear for Every Age** | Designed to be understood at a glance by kids and grandparents alike: **SF Pro Rounded**, monospaced digits, always-colorful prayer icons & times (even after Isya), **S / M / L / XL** sizing, unified dark-glass Settings/Onboarding/About, VoiceOver support, and **English + Bahasa Indonesia**. |
| **Respectful Alerts** | Configurable pre-reminder + on-time arrival card (with 1-click **Preview card** in Settings), self-made gentle chime or silent visual glow, timed **Mute** (1 hour / next prayer / indefinite), and **late-wake silence** if your Mac was asleep. |
| **Private & Sandboxed** | macOS **App Sandbox** + Hardened Runtime with exact least-privilege entitlements, reduced-accuracy one-shot location rounded to 2 decimals, `PrivacyInfo.xcprivacy` (`Data Not Collected`), and zero analytics. |

---

## Performance

The always-on pill and menu bar are built in **plain AppKit + Core Animation** with event-driven one-shot timers (zero polling when idle). The Metal Earth backdrop and SwiftUI Settings/Onboarding/About windows are created lazily on open and released on close.

| Metric | Budget | Verified Result (Apple Silicon) |
|---|---|---|
| **Idle memory (pill only)** | `< 25 MB` | **`17.0 MB`** physical footprint (`footprint`) |
| **Idle CPU** | `~0%` | **`0.0%`** (zero wakeups between events) |
| **Universal DMG size** | `< 5 MB` | **`2.0 MB`** (`arm64` + `x86_64`) |
| **Core logic test suite** | All passing | **`37 / 37`** assertions passing |
| **Sandbox & Privacy audit** | Least privilege | **`PASS`** (`scripts/check_entitlements.sh`) |

---

## Shortcuts & Controls

| Action | Result |
|---|---|
| **Click pill / `⌄`** | Expand today's prayer schedule & Focus card |
| **Click `⌃`, `✕ Close`, or `Esc`** | Collapse back to pill |
| **Drag pill or card** | Move anywhere on screen (remembers position) |
| **`Space`** *(card open)* | Start / Pause Focus |
| **`Ctrl + Option + P`** | Toggle floating pill visibility |
| **Right-click pill / Menu Bar / Dock** | Size, Pin mode, Mute, Settings (`⌘,`), About, Quit (`⌘Q`) |

---

## Build & Verify Locally

<details>
<summary>Commands for building, testing, auditing entitlements, and creating a DMG</summary>

```bash
git clone https://github.com/elfandrifitrah/Wal-Asri.git
cd Wal-Asri

# Run core domain unit tests (37 assertions)
swift run ShalatCoreTestRunner

# Build Wal-Asri.app for your current Mac architecture
bash scripts/bundle_app.sh

# Build Universal Wal-Asri.app (arm64 + x86_64) and package Wal-Asri-1.0.0.dmg
bash scripts/create_dmg.sh

# Audit exact least-privilege App Sandbox entitlements & PrivacyInfo.xcprivacy
bash scripts/check_entitlements.sh

# Verify bundle size, steady-state idle memory, and idle CPU
bash scripts/measure.sh
```

</details>

<details>
<summary>First launch note (macOS Gatekeeper for manual DMG installs)</summary>

If you downloaded the `.dmg` manually in a browser instead of using `install.sh`, macOS Gatekeeper may warn on first launch because this community build is ad-hoc signed rather than notarized:
1. Drag `Wal-Asri.app` into **Applications**, attempt to open it once, then go to **System Settings → Privacy & Security → Open Anyway**, **or**
2. Run `xattr -cr /Applications/Wal-Asri.app` in Terminal.

</details>

<details>
<summary>Uninstall</summary>

```bash
curl -fsSL https://raw.githubusercontent.com/elfandrifitrah/Wal-Asri/main/uninstall.sh | bash
```

</details>

---

## Privacy & Acknowledgements

- **Privacy Policy:** [docs/PRIVACY_POLICY.md](docs/PRIVACY_POLICY.md) — No servers, no telemetry, no accounts.
- **Prayer Time Math:** Powered by [Adhan-Swift](https://github.com/batoulapps/adhan-swift) (MIT License, Copyright © 2016 Batoul Apps).
- **Disclaimer:** Prayer times are calculated mathematically; please verify with your local mosque or regional authority (e.g. Kemenag RI) and adjust minute offsets under **Settings → Advanced** if needed.

---

<p align="center">Built by <strong>PapaTristan</strong> · Love from Bekasi ❤️</p>
