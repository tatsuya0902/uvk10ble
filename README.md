# UV-K10 Pro (`UVK10 BLE`)

Native iOS 16+ SwiftUI & UIKit Bluetooth Low Energy (BLE) companion app for the **Quansheng UV-K10 Pro** handheld amateur radio transceiver (stock firmware `v8.02.16`).

---

## Features

### 1. Map & APRS
- Native Apple Maps (`MKMapView`) rendering with standard APRS Primary & Alternate symbol tables and live station updates (without forced auto-recentering).
- Built-in APRS-IS client with local station caching and configurable age filtering (`15m`–`24h`).
- Automatic WGS-84 ↔ GCJ-02 display correction for mainland China on Apple Maps while keeping all internal APRS packets, BLE GPS sync, and satellite calculations in pure WGS-84.
- Live AX.25 packet monitor, position beaconing, and APRS messaging over BLE.

### 2. Amateur Satellites & Doppler
- Onboard SGP4 pass predictor with 18-hour upcoming pass lists and full horizon-to-horizon (`0°` AOS/LOS) ground track previews.
- One-tap 5-step Doppler memory channel generation (`CH-991`–`CH-995`) for all supported satellites, including ISS SSTV, with automatic band-attribute updates and radio reboot.

### 3. Radio Dashboard
- Displays BLE connection state, active protocol profile, live VFO A/B frequency/channel mode, and Dual Watch status.
- **Sync Time & Location (`0x02BC`)**: Syncs iPhone RTC time and live Bluetooth GPS coordinates directly to radio RAM—instant without rebooting and without overwriting Flash Fixed Position.

### 4. Wireless Channel Programming
- Read, edit, and write up to **1,024 memory channels** (`0x000000`, 64 bytes/channel), including RX frequency, TX offset & direction, TX power (`Low (L)` / `High (H)` / `Ultra High (T)`), bandwidth (`25 kHz` / `12.5 kHz`), modulation (`FM` / `AM` / `SSB` / `CW`), step, CTCSS tones, and 16-byte channel names.
- Local-first editing: tapping **Save** saves edits locally; tapping **Write to Radio** writes channels together with the `0x011000` band-attribute table and automatically reboots the radio (`0x05DD`).
- Offline `.bin` and `.csv` backup, export, and import.

### 5. Radio Settings & Read-Only Hardware Backup
- Complete stock `v8.02.16` **System Settings** (`0x013000`, `0x128` B) and **APRS Settings** (`0x01E000`, `256` B) aligned with the official UV-K10 Pro user manual and factory memory map (`General Settings`, `Service & Work Settings`, `Accessories & Host Info`, `APRS Settings (Menu 9)`).
- **Read-Only Calibration & Full Flash Backup**: Safely back up the 4 KB factory calibration sector (`0x020000`, with SHA-256 verification) and the full 2 MB external flash (`0x000000`–`0x1FEFFF`).
- Built-in English communication log viewer with copy, `.txt` export, and clear controls.
- In-app runtime language switcher supporting **6 languages**: English (default), 简体中文, 繁體中文, 日本語, Français, and Español.

---

## Hardware Safety & Protected Memory Regions

| Flash Address | Region | Access Policy |
|---|---|---|
| `0x000000`–`0x00FFFF` | Memory Channels (1,024 × 64 B) | Read / Write (syncs `0x011000`) |
| `0x011000`–`0x0113FF` | Channel Band Attribute Table (1,024 × 1 B) | Read / Write |
| `0x013000`–`0x013127` | System Settings (`0x128` B) | Read / Write (preserves unmapped bytes) |
| `0x015000`–`0x01500F` | Active VFO A/B Screen Slots | Read-Only |
| `0x01E000`–`0x01E0FF` | APRS Configuration (`256` B) | Read / Write (preserves unmapped bytes) |
| `0x020000`–`0x020FFF` | Factory Calibration Sector (4 KB) | **Strictly Read-Only (write blocked)** |
| `0x022000`–`0x025FFF` | APRS RX Log (64 × 256 B) | Read-Only |
| `0x0A0000+` | Si4732 SSB Patch | **Write Blocked** |
| `0x1FF000+` | Device Info & Serial | **Write Blocked** |

- Factory-test commands (`0x02D7` / `0x02DF`) are completely excluded to prevent locking the radio in test mode.
- The PhyPlus BLE OTA service (`5833FF01-...`) is strictly ignored; all communication uses the transparent UART service `0xFF12` (`FFF2` write / `FFF3` notify).

---

## Requirements & Building from Source

- **Xcode 15+** / **iOS 16.0+** (iPhone, Portrait)
- **Quansheng UV-K10 Pro** with stock firmware `v8.02.16` and Bluetooth enabled (Menu `10-3 BT`)

1. Open `UVK10BLE.xcodeproj` in Xcode.
2. Under **Signing & Capabilities**, select your Apple Developer Team and configure a unique Bundle Identifier.
3. Connect an iPhone and run (**⌘R**), or select **Any iOS Device (arm64)** and run **Product → Archive**.

---

## Project Structure

```text
UVK10BLE/
├── UVK10BLE.xcodeproj        # Xcode project
├── README.md                 # Project overview
├── RELEASE.md                # App Store release & submission guide
├── LICENSE                   # MIT License
├── docs/                     # 6-language GitHub Pages (Support & Privacy Policy)
│   ├── index.html
│   ├── support.html
│   └── privacy.html
└── UVK10BLE/
    ├── UVK10BLEApp.swift     # App entry point & 5-tab navigation
    ├── Info.plist            # BLE & Location permissions, bluetooth-central mode
    ├── Models/               # BLE protocol framing, Flash memory map, AX.25/APRS codec
    ├── Services/             # CoreBluetooth manager, RadioStore, APRS-IS, SGP4, Backup, L10n
    ├── Views/                # SwiftUI tabs & native MKMapView wrapper
    └── *.lproj/              # en, zh-Hans, zh-Hant, ja, fr, es localizations
```

---

## Documentation & License

- **App Store Release Guide**: [RELEASE.md](RELEASE.md)
- **Support & Privacy Policy (6 Languages)**: [docs/support.html](docs/support.html) · [docs/privacy.html](docs/privacy.html)
- **License**: Released under the [MIT License](LICENSE).
