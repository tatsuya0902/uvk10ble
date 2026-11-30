# UV-K10 Pro — App Store Release & Submission Guide

This document contains the complete **Apple App Store Connect** metadata, compliance declarations, privacy nutrition labels, review notes, hardware verification checklist, and Xcode Archive/TestFlight submission workflow for **UV-K10 Pro** (`com.gowhan.uvk10ble`).

---

## 1. Build & Signing Configuration

| Field | Value |
|---|---|
| **Display Name (`CFBundleDisplayName`)** | `UV-K10 Pro` |
| **Bundle Name (`CFBundleName`)** | `UVK10 BLE` |
| **Bundle Identifier** | `com.gowhan.uvk10ble` |
| **Version (`MARKETING_VERSION`)** | `1.0.0` |
| **Build (`CURRENT_PROJECT_VERSION`)** | `1` *(increment for every App Store Connect upload)* |
| **Development Team** | `SPL832P6J9` |
| **Deployment Target** | `iOS 16.0` (iPhone, Portrait) |
| **Primary Language** | English (U.S.) |
| **Supported Localizations** | `en`, `zh-Hans`, `zh-Hant`, `ja`, `fr`, `es` |
| **Background Modes** | `bluetooth-central` (`Uses Bluetooth LE accessories`) |
| **Category** | Primary: `Utilities` / Secondary: `Navigation` |

---

## 2. App Store Connect Metadata (Character-Limit Compliant)

### 2.1 English (U.S.) — Primary Storefront

- **App Name** *(max 30 chars)*:
  `UV-K10 Pro`
- **Subtitle** *(max 30 chars)*:
  `BLE Radio, APRS & Satellite`
- **Promotional Text** *(max 170 chars — editable without new build)*:
  `Wirelessly program channels, sync phone GPS & time, monitor VFO A/B status, track APRS stations, and predict amateur satellite passes for your UV-K10 Pro.`
- **Keywords** *(max 100 chars, comma-separated, no spaces after commas)*:
  `ham radio,aprs,amateur radio,ble,transceiver,satellite,doppler,vhf,uhf,walkie talkie,k10,programming`
- **Description** *(max 4,000 chars)*:
  > **UV-K10 Pro** is a native iOS Bluetooth Low Energy (BLE) companion app designed for the Quansheng UV-K10 Pro handheld amateur radio transceiver (stock firmware v8.02.16).
  >
  > **Live Radio Dashboard**
  > • View real-time VFO A/B frequency, channel mode, and dual-watch status over BLE.
  > • Sync your iPhone's clock and GPS position directly to the radio's Bluetooth GPS memory with one tap—no reboot required and without overwriting your stored Fixed Position.
  >
  > **Wireless Channel & Settings Programming**
  > • Read, edit, and write up to 1,024 memory channels wirelessly, including RX frequency, offset, TX power, bandwidth, modulation (FM/AM/SSB/CW), step, CTCSS tones, and channel names.
  > • Configure General, Work, Accessories, and complete Menu 9 APRS settings with offline JSON backup and import.
  > • Automatically updates channel band attributes and reboots the radio cleanly after writes.
  >
  > **APRS Map, Monitor & Messaging**
  > • Track nearby APRS stations on native Apple Maps with standard APRS symbol tables, local APRS-IS caching, and configurable age filters (15 min to 24 hr).
  > • Monitor live AX.25 packets, send position beacons, and exchange APRS messages over BLE.
  >
  > **Amateur Satellite Tracking & Doppler**
  > • Predict 18-hour amateur satellite passes using an onboard SGP4 engine and preview full horizon-to-horizon ground tracks.
  > • Generate and write 5-step Doppler memory channels (CH-991 to CH-995) for all supported satellites, including ISS SSTV.
  >
  > **Read-Only Hardware Backup & Safety**
  > • Safely back up the 4 KB factory calibration sector (with SHA-256 checksum) and full 2 MB external flash memory.
  > • Built-in write protection blocks writes to calibration, Si4732 patch, device info, and OTA regions.
  >
  > **Note:** Wireless radio programming and RF APRS require a Quansheng UV-K10 Pro transceiver with Bluetooth enabled. APRS-IS map monitoring, satellite pass prediction, and offline channel/settings editing work without hardware connected.
- **What's New in Version 1.0.0**:
  > Initial release of UV-K10 Pro for stock firmware v8.02.16:
  > • Live BLE dashboard with VFO A/B status and one-tap Time & BT Location sync.
  > • Full 1,024-channel and system/APRS settings programming with offline backup/import.
  > • Native APRS map with APRS-IS caching, packet monitor, and messaging.
  > • 18-hour amateur satellite pass prediction with 5-step Doppler channel programming.
  > • Read-only 4 KB calibration and 2 MB full flash backup.

### 2.2 简体中文 (`zh-Hans`) — Localized Storefront

- **App 名称** *(≤ 30 字符)*:
  `UV-K10 Pro`
- **副标题** *(≤ 30 字符)*:
  `蓝牙写频、APRS 与卫星追踪`
- **宣传文本** *(≤ 170 字符)*:
  `通过蓝牙无线读写频道与完整设置，实时查看双段状态，一键同步时间与蓝牙定位，并集成 APRS 地图与业余卫星多普勒预报。`
- **关键词** *(≤ 100 字符)*:
  `业余无线电,对讲机,写频,APRS,卫星,多普勒,蓝牙,UVK10,泉盛,电台,手台,定位`
- **描述**:
  > **UV-K10 Pro** 是专为泉盛 UV-K10 Pro 业余无线电手台（原厂固件 v8.02.16）打造的原生 iOS 低功耗蓝牙（BLE）伴侣应用。
  >
  > **实时电台面板**
  > • 实时查看 A/B 双频频率、VFO/频道模式与双守候状态。
  > • 一键通过蓝牙同步手机时间与实时 GPS 定位，即时生效、无需重启，且不改写电台固定坐标。
  >
  > **无线写频与完整设置**
  > • 无线读取、编辑与写入多达 1024 个记忆信道，支持频率、差频、功率、带宽、调制（FM/AM/SSB/CW）、步进、CTCSS 亚音与信道名称，并支持离线备份与导入。
  > • 可视化配置基本设置、工作模式、配件信息与 Menu 9 完整 APRS 参数，写入后自动更新频段属性并重启生效。
  >
  > **APRS 地图、监听与消息**
  > • 基于原生地图渲染标准 APRS 图标，支持 APRS-IS 本地缓存、时间窗口过滤与实时数据包监听及消息收发。
  >
  > **业余卫星预报与多普勒写频**
  > • 内置 SGP4 轨道引擎，提供未来 18 小时过境预报与完整地面轨迹预览，支持一键写入 5 步多普勒频道（CH-991～CH-995，含 ISS SSTV）。
  >
  > **只读备份与硬件安全保护**
  > • 支持只读备份 4 KB 出厂校准区（含 SHA-256 校验）与 2 MB 整片外置 Flash，严格禁止写入校准区、设备信息区及 OTA 通道。
  >
  > **提示**：无线写频、实时遥测与射频 APRS 需连接开启蓝牙的 UV-K10 Pro 手台；APRS-IS 地图浏览、卫星过境预报及离线写频编辑无需硬件即可使用。

---

## 3. App Store Review Guidelines & Compliance Checklist

### 3.1 App Review Information (Copy into App Store Connect → App Review Notes)
> **Hardware Companion Note (Guideline 2.1 / 2.5):**
> UV-K10 Pro is a BLE companion app for the Quansheng UV-K10 Pro handheld amateur radio transceiver.
>
> **How to test without physical radio hardware:**
> 1. **Map / APRS Tab**: Connects to public read-only APRS-IS servers to display live amateur radio stations on Apple Maps with standard APRS symbols, age filtering, and packet monitoring.
> 2. **Satellite Tab**: Computes live 18-hour amateur satellite passes (ISS, SO-50, AO-91, etc.) using your location or default coordinates and previews horizon-to-horizon ground tracks.
> 3. **Channels & Settings Tabs**: Support offline editing, JSON backup export, and offline import without a radio connected.
> 4. **Language Switching**: Settings → App Language supports instant switching across 6 languages.
>
> **Background Mode Justification (`bluetooth-central`):**
> Used strictly to maintain an active BLE connection with the UV-K10 Pro transceiver while the app is backgrounded during long read-only flash backups (2 MB) and while receiving incoming APRS AX.25 frames pushed from the radio.
>
> **Demo Account:** Not required (no user login or account creation).

### 3.2 Purpose Strings (`Info.plist` — Verified)
- `NSBluetoothAlwaysUsageDescription`: Explains BLE connection to UV-K10 Pro for telemetry, channel/settings programming, location sync, and APRS frames. *(Localized in all 6 `InfoPlist.strings` files.)*
- `NSLocationWhenInUseUsageDescription`: Explains location use for APRS map display, syncing phone coordinates to the radio, and calculating satellite passes & Doppler shift. *(Localized in all 6 `InfoPlist.strings` files.)*
- **Note**: Before final submission, verify `CFBundleDevelopmentRegion` in `Info.plist` is set to `en` if English is your primary App Store language.

### 3.3 App Privacy (Nutrition Labels)
- **Does this app collect data?** → **Yes** (Precise Location is used for app functionality; no third-party analytics, no advertising SDKs, no tracking).
- **Location → Precise Location**:
  - Purpose: **App Functionality** (local map centering, satellite pass calculation, user-initiated APRS-IS filter & BLE GPS sync).
  - Linked to User Identity: **No**.
  - Used for Tracking: **No**.
- **Required URLs** *(must be publicly accessible HTTPS pages before submission)*:
  - **Privacy Policy URL**: Host a concise static privacy policy (e.g., via GitHub Pages) stating that location and Bluetooth data stay on-device or are transmitted only when the user enables APRS-IS / radio sync, with zero third-party ad tracking.
  - **Support URL**: Link to your project support page or GitHub Issues page.

### 3.4 Export Compliance & Age Rating
- **Export Compliance (ITSAppUsesNonExemptEncryption)**:
  - Does your app use encryption? → **Yes** (standard HTTPS/TLS via Apple `URLSession` for TLE downloads and standard iOS APIs) → Qualifies for **Standard / Exempt Encryption** (`ITSAppUsesNonExemptEncryption = NO` can be added to `Info.plist` to skip the prompt on every TestFlight build).
- **Age Rating**: **4+** (no objectionable content, no gambling, no user-generated unmoderated social feed beyond standard amateur radio APRS telemetry).
- **Required Screenshots** (App Store Connect):
  - **iPhone 6.9" Display** (`1320 × 2868` or `1290 × 2796` px, Portrait) — minimum 3, recommended 5 screenshots showing: (1) Radio Home with VFO A/B, battery & RSSI, (2) APRS Map with stations, (3) Satellite Pass & Ground Track, (4) Channel Editor, (5) Radio & APRS Settings.

---

## 4. Pre-Release Hardware Verification Checklist

Run on a physical iPhone + UV-K10 Pro (`v8.02.16`) before archiving:
- [ ] Fresh install: Bluetooth & Location permission prompts appear cleanly in English (and match system/app language).
- [ ] Radio Home: Live VFO A/B, **Battery Voltage (`0x02D1`)**, and **RSSI / S-Meter (`0x02CF`)** update automatically without freezing or entering factory test mode.
- [ ] Sync Time & Location (`0x02BC`): Radio clock updates, bottom-left BT GPS icon appears, and Menu `9-19` Fixed Position remains untouched.
- [ ] Channels: Read channels, edit `CH-001` frequency/name, write back → radio reboots automatically (`0x05DD`) and switches to the updated `CH-001`.
- [ ] Settings: Read Settings & APRS (`0x013000` / `0x01E000`), confirm values match the radio menu, modify a setting, write & reboot → verify persistence.
- [ ] Backup: Complete 4 KB calibration backup (`0x020000`) and 2 MB full flash backup (`0x000000..0x1FEFFF`) and export `.bin` files.
- [ ] Offline / Non-hardware check: Airplane-free cold launch without radio connected shows APRS-IS stations on Map and 18-hour passes on Satellite tab cleanly (matches App Review flow).

---

## 5. Build, Archive & Submission Steps (Xcode)

1. **Syntax & Localization Lint**:
   ```bash
   swiftc -parse $(find /Users/haowang/radio/UVK10BLE/UVK10BLE -name "*.swift")
   for f in /Users/haowang/radio/UVK10BLE/UVK10BLE/*.lproj/*.strings; do plutil -lint "$f"; done
   ```
2. **Open Project & Verify Signing**:
   - Open `/Users/haowang/radio/UVK10BLE/UVK10BLE.xcodeproj` in Xcode.
   - Select Target `UVK10BLE` → **Signing & Capabilities**: verify Team `SPL832P6J9`, Bundle ID `com.gowhan.uvk10ble`, and Background Mode `Uses Bluetooth LE accessories`.
   - Confirm `Version` (`1.0.0`) and increment `Build` (`1`, `2`, ...) under **General → Identity**.
3. **Archive & Upload**:
   - Select destination **Any iOS Device (arm64)**.
   - Click **Product → Archive**.
   - In **Organizer**, click **Distribute App → App Store Connect → Upload**.
4. **TestFlight & App Store Submission**:
   - Wait for build processing in App Store Connect → test via **TestFlight** on physical iPhone.
   - Attach screenshots, Privacy Policy URL, Support URL, App Privacy answers, and Review Notes from Sections 2–3 above, then click **Add for Review → Submit to App Review**.
