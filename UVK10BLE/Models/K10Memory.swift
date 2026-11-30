import Foundation

/// UV-K10 Pro 原厂固件（v8.02.16）外置 Flash 存储结构（按官方 QUANSHENG App K8.json 与真机转储核对）
/// 保护区：0x020000 校准（只读）、0x0A0000 Si4732 补丁、0x1FF000 设备信息，绝不写入
enum K10MemoryMap {
    static let channelsBase: UInt32      = 0x000000 // 最多 1024 条 × 64 B = 64 KiB
    static let channelRecordSize: Int    = 64
    static let maxChannels: Int          = 1024
    static let defaultScanChannels: Int  = 128      // 默认快速读取前 128 信道，可展开至全部

    static let vfoRecordsBase: UInt32    = 0x010000 // 原厂 7 频段 × A/B VFO 64B 频率记录
    static let channelAttrBase: UInt32   = 0x011000 // 频道属性/频段表 (1024 B: 0..6 对应 F1..F7, 0xFF=空)
    static let settingsBase: UInt32      = 0x013000 // 原厂系统设置块 (0x128 B)
    static let settingsSize: Int         = 0x128
    static let vfoStateBase: UInt32      = 0x015000 // 当前 A/B 屏槽位号 (ScreenChannel/FreqChannel/MrChannel)
    static let vfoStateSize: Int         = 0x10

    static let aprsConfigBase: UInt32    = 0x01E000 // 原厂 APRS 设置块 (256 B)
    static let aprsConfigSize: Int       = 0x100

    static let calibrationBase: UInt32   = 0x020000 // 出厂校准扇区 (4096 B, 严格只读)
    static let calibrationSize: Int      = 0x1000
    static let batteryCalOffset: Int     = 0x0118   // 6 × u16 ADC 校准点

    static let aprsLogBase: UInt32       = 0x022000 // 原厂 APRS 接收日志 64 × 256 B
    static let aprsLogSlots: Int         = 64
    static let aprsLogSlotSize: Int      = 256
}

// MARK: - 64-Byte Stock Channel Model (0x000000)

enum K10TxPower: UInt8, CaseIterable, Identifiable, Codable {
    case low = 0
    case medium = 1
    case high = 2

    var id: UInt8 { rawValue }
    var label: String {
        switch self {
        case .low: return "Low (L)"
        case .medium: return "High (H)"
        case .high: return "Ultra High (T)"
        }
    }
}

enum K10Bandwidth: UInt8, CaseIterable, Identifiable, Codable {
    case wide = 0   // 25 kHz
    case narrow = 1 // 12.5 kHz

    var id: UInt8 { rawValue }
    var label: String { self == .wide ? "宽带 25k" : "窄带 12.5k" }
}

enum K10Modulation: UInt8, CaseIterable, Identifiable, Codable {
    case fm = 0
    case am = 1
    case usb = 2
    case cw = 3

    var id: UInt8 { rawValue }
    var label: String {
        switch self {
        case .fm: return "FM"
        case .am: return "AM"
        case .usb: return "SSB"
        case .cw: return "CW"
        }
    }
}

enum K10OffsetDirection: UInt8, CaseIterable, Identifiable, Codable {
    case none = 0
    case plus = 1
    case minus = 2

    var id: UInt8 { rawValue }
    var label: String {
        switch self {
        case .none: return "无差频"
        case .plus: return "+ 正差"
        case .minus: return "- 负差"
        }
    }
}

struct K10Channel: Identifiable, Equatable, Codable {
    var index: Int                  // 0-based (CH-001 == index 0)
    var rxFreq10Hz: UInt32          // +0x00: 10 Hz 单位，如 43002500 = 430.02500 MHz
    var txOffset10Hz: UInt32        // +0x04: 10 Hz 单位
    var offsetDir: K10OffsetDirection // +0x0C: frequency_difference_direction (0=None, 1=+, 2=-)
    var txPower: K10TxPower         // +0x10: power (0=Low, 1=High, 2=Ultra High)
    var bandwidth: K10Bandwidth     // +0x0D: bandwidth (0=25kHz, 1=12.5kHz)
    var modulation: K10Modulation   // +0x15: demode (0=FM, 1=AM, 2=SSB, 3=CW)
    var stepIndex: UInt8 = 4        // +0x17: step / noiseFloor
    var rxCtcssTenths: UInt16       // +0x28: 0.1 Hz，如 1000 = 100.0 Hz，0 = 无
    var txCtcssTenths: UInt16       // +0x2C: 0.1 Hz
    var name: String                // +0x18: 最多 16 字节 ASCII
    var rawBytes: Data              // 保留未知原始字节，避免回写破坏原厂扩展标志

    var id: Int { index }

    static let stepTableKHz: [Double] = [2.5, 5.0, 6.25, 10.0, 12.5, 25.0, 8.33, 0.01, 0.05, 0.1, 0.25, 0.5, 1.0, 1.25, 9.0, 15.0, 20.0, 30.0, 50.0, 100.0]

    var stepKHz: Double {
        let idx = Int(stepIndex)
        return idx < Self.stepTableKHz.count ? Self.stepTableKHz[idx] : 12.5
    }

    var formattedStep: String {
        let s = stepKHz
        if s.truncatingRemainder(dividingBy: 1) == 0 { return String(format: "%.0fk", s) }
        return String(format: "%.2fk", s).replacingOccurrences(of: "0k", with: "k")
    }

    var isEmpty: Bool {
        rxFreq10Hz == 0 || rxFreq10Hz == 0xFFFF_FFFF
    }

    /// 原厂 0x011000 频道属性字节：0..6 对应 F1..F7 频段，空信道写 0xFF
    var attrByte: UInt8 {
        if isEmpty { return 0xFF }
        let f = rxFreqMHz
        if f < 76.0 { return 0 }
        if f < 136.0 { return 1 }
        if f < 174.0 { return 2 }
        if f < 350.0 { return 3 }
        if f < 400.0 { return 4 }
        if f < 470.0 { return 5 }
        return 6
    }

    var rxFreqMHz: Double {
        get { Double(rxFreq10Hz) / 100_000.0 }
        set { rxFreq10Hz = UInt32(max(0, (newValue * 100_000.0).rounded())) }
    }

    var txOffsetMHz: Double {
        get { Double(txOffset10Hz) / 100_000.0 }
        set { txOffset10Hz = UInt32(max(0, (newValue * 100_000.0).rounded())) }
    }

    var formattedRxFreq: String {
        isEmpty ? L10n.tr("空信道") : String(format: "%.5f MHz", rxFreqMHz)
    }

    var formattedTone: String {
        if rxCtcssTenths == 0 && txCtcssTenths == 0 { return L10n.tr("无亚音") }
        if rxCtcssTenths == txCtcssTenths {
            return String(format: "CTCSS %.1f", Double(rxCtcssTenths) / 10.0)
        }
        return String(format: "R:%.1f / T:%.1f", Double(rxCtcssTenths) / 10.0, Double(txCtcssTenths) / 10.0)
    }

    static func empty(index: Int) -> K10Channel {
        K10Channel(
            index: index,
            rxFreq10Hz: 0,
            txOffset10Hz: 0,
            offsetDir: .none,
            txPower: .high,
            bandwidth: .wide,
            modulation: .fm,
            stepIndex: 4,
            rxCtcssTenths: 0,
            txCtcssTenths: 0,
            name: String(format: "CH-%03d", index + 1),
            rawBytes: Data(repeating: 0xFF, count: K10MemoryMap.channelRecordSize)
        )
    }

    static func decode(index: Int, raw: Data) -> K10Channel {
        guard raw.count >= K10MemoryMap.channelRecordSize else {
            return .empty(index: index)
        }
        let rxf = raw.readUInt32LE(at: 0)
        if rxf == 0 || rxf == 0xFFFF_FFFF {
            return K10Channel(
                index: index, rxFreq10Hz: 0, txOffset10Hz: 0,
                offsetDir: .none, txPower: .high, bandwidth: .wide, modulation: .fm,
                stepIndex: 4, rxCtcssTenths: 0, txCtcssTenths: 0,
                name: "", rawBytes: Data(raw.prefix(64))
            )
        }
        let off = raw.readUInt32LE(at: 4)
        let dir = K10OffsetDirection(rawValue: raw[0x0C] & 0x03) ?? .none
        let bw = K10Bandwidth(rawValue: raw[0x0D] & 0x01) ?? .wide
        let pwr = K10TxPower(rawValue: min(2, raw[0x10])) ?? .high
        let mod = K10Modulation(rawValue: min(3, raw[0x15])) ?? .fm
        let step = raw[0x17]
        let name = raw.readCString(at: 0x18, maxLength: 16)
        let rxCt = raw.readUInt16LE(at: 0x28)
        let txCt = raw.readUInt16LE(at: 0x2C)

        return K10Channel(
            index: index,
            rxFreq10Hz: rxf,
            txOffset10Hz: off,
            offsetDir: dir,
            txPower: pwr,
            bandwidth: bw,
            modulation: mod,
            stepIndex: step,
            rxCtcssTenths: rxCt == 0xFFFF ? 0 : rxCt,
            txCtcssTenths: txCt == 0xFFFF ? 0 : txCt,
            name: name,
            rawBytes: Data(raw.prefix(64))
        )
    }

    func encode() -> Data {
        if isEmpty {
            return Data(repeating: 0xFF, count: K10MemoryMap.channelRecordSize)
        }
        var out = rawBytes.count == 64 ? rawBytes : Data(repeating: 0, count: 64)
        if out.allSatisfy({ $0 == 0xFF }) {
            out = Data(repeating: 0, count: 64)
            out[0x17] = 0x04
        }

        var rxf = rxFreq10Hz.littleEndian
        var off = txOffset10Hz.littleEndian
        withUnsafeBytes(of: &rxf) { out.replaceSubrange(0..<4, with: $0) }
        withUnsafeBytes(of: &off) { out.replaceSubrange(4..<8, with: $0) }

        out[0x0C] = offsetDir.rawValue
        out[0x0D] = bandwidth.rawValue
        out[0x10] = txPower.rawValue
        out[0x15] = modulation.rawValue
        out[0x17] = stepIndex

        // 0x18..0x27 名称（16 字节零填充）
        var nameBytes = Array(name.prefix(16).utf8)
        while nameBytes.count < 16 { nameBytes.append(0) }
        out.replaceSubrange(0x18..<0x28, with: nameBytes)

        // 0x28 RX CTCSS (u32 LE), 0x2C TX CTCSS (u32 LE)
        var rct = UInt32(rxCtcssTenths).littleEndian
        var tct = UInt32(txCtcssTenths).littleEndian
        withUnsafeBytes(of: &rct) { out.replaceSubrange(0x28..<0x2C, with: $0) }
        withUnsafeBytes(of: &tct) { out.replaceSubrange(0x2C..<0x30, with: $0) }
        out[0x0A] = rxCtcssTenths > 0 ? 1 : 0
        out[0x0B] = txCtcssTenths > 0 ? 1 : 0

        return out
    }
}

// MARK: - Stock System Settings (0x013000, 0x128 B)

enum K10ScanResumeMode: Int, CaseIterable, Identifiable, Codable {
    case time = 0, carrier = 1, search = 2
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .time: return "时间 (TO)"
        case .carrier: return "载波 (CO)"
        case .search: return "停止 (SE)"
        }
    }
}

enum K10RogerMode: Int, CaseIterable, Identifiable, Codable {
    case off = 0, roger = 1, mdc = 2
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .off: return "关闭"
        case .roger: return "ROGER"
        case .mdc: return "MDC"
        }
    }
}

enum K10PowerOnDisplay: Int, CaseIterable, Identifiable, Codable {
    case full = 0, custom = 1, voltage = 2, picture = 3, none = 4
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .full: return "Full"
        case .custom: return "Custom"
        case .voltage: return "Voltage"
        case .picture: return "Picture"
        case .none: return "None"
        }
    }
}

enum K10AprsPosSource: Int, CaseIterable, Identifiable, Codable {
    case gnss = 0, fixed = 1, bluetooth = 2
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .gnss: return "机内 GNSS"
        case .fixed: return "固定坐标 (FIX)"
        case .bluetooth: return "手机蓝牙定位 (BT)"
        }
    }
}

enum K10AprsBeaconFormat: Int, CaseIterable, Identifiable, Codable {
    case normal = 0, micE = 1
    var id: Int { rawValue }
    var label: String { self == .normal ? "标准位置 (NORMAL)" : "压缩 Mic-E" }
}

struct K10StockSettings: Equatable, Codable {
    // 按官方 QUANSHENG App K8.json 与真机 0x013000 (0x128 B) 核对映射
    var mainVfoB: Bool = false        // +0x00: mainChannel (0=A, 1=B)
    var squelch: Int = 4              // +0x01: noiseFloor / SQL (0..9)
    var txTotMinutes: Int = 1         // +0x02: TOT (0..10 min)
    var voxEnable: Bool = false       // +0x05: voxSwitch
    var voxLevel: Int = 0             // +0x06: voxLevel (0..9)
    var micGain: Int = 2              // +0x07: mic (0..4 => Grade 1..5)
    var channelDisplayMode: Int = 0   // +0x09: channelShowMode (0=Freq, 1=ChNo, 2=Name)
    var batterySave: Int = 4          // +0x0B: powerSavingMode (0..4)
    var dualWatch: Bool = true        // +0x0C: dual_watch (TDR)
    var backlightSec: Int = 5         // +0x0D: autoBacklightMode (0..11)
    var dwLockSec: Int = 0            // 保留字段（+0x0E 为 call_channel，避免误写）
    var keyBeep: Bool = true          // +0x10: beep
    var sideKey1Short: Int = 2        // +0x11: key1ShortPress (0..11)
    var sideKey1Long: Int = 10        // +0x12: key1LongPress (0..11)
    var sideKey2Short: Int = 6        // +0x13: key2ShortPress (0..11)
    var sideKey2Long: Int = 11        // +0x14: key2LongPress (0..11)
    var scanResume: K10ScanResumeMode = .carrier  // +0x15: scanRestoreMode (0..2)
    var autoKeyLock: Bool = false     // +0x16: autoLock
    var powerOnDisplay: K10PowerOnDisplay = .custom // +0x17: powerOnInterfaceSelect (0..4)
    var alarmMode: Int = 0            // +0x18: alarmMode (0=Local, 1=Distant)
    var rogerMode: K10RogerMode = .off // +0x19: end_talk (0=Off, 1=Roger, 2=MDC)
    var rpSte: Int = 0                // +0x1A: repeater_tail_tone (0..10)
    var tailEliminate: Bool = true    // +0x1B: tail_tone (STE)
    var bleEnable: Bool = true        // +0x1C: bluetooth
    var talkBeep: Bool = false        // +0x1D: call_permit_tone
    var timeZoneOffset: Int = 8       // +0x1E..0x1F: timeZone u16 index (23=UTC+0, 39=UTC+8)
    var si4732Enable: Bool = true     // +0x20: radio_work_mode (0=Radio Only, 1=Radio+CH)
    var trxBkColor: Bool = true       // +0x21: screenBacklightIndicator (TRX BK Color)
    var radioLanguage: Int = 1        // +0x23: languageConfig (0=Chinese, 1=English)
    var rgbRed: Int = 100             // +0x24: redBacklightBrightness (0..100)
    var rgbGreen: Int = 100           // +0x25: greenBacklightBrightness (0..100)
    var rgbBlue: Int = 60             // +0x26: blueBacklightBrightness (0..100)
    var gpsEnable: Bool = true        // +0x27: gps
    var sbarEnable: Bool = true       // +0x28: sbar
    var menuTimeoutSec: Int = 8       // +0x29: interface reset / menu timeout (8..200s)
    var sideTone: Bool = true         // +0x2B: signalSideTone
    var decodeRsp: Int = 1            // +0x2C: signalDecodeResponse (0..3)
    var sideKey3Short: Int = 8        // +0x2E: key3ShortPress (0..11)
    var sideKey3Long: Int = 8         // +0x2F: key3LongPress (0..11)
    var cwPitchHz: Int = 800          // +0x32..0x33: cwFrequencyOffset (400..1500 Hz)
    var crossBand: Bool = false       // 保留字段
    var welcomeText: String = "UV-K10 Pro"        // +0xF8..0x107: logo1 (16 B)
    var bleName: String = "UV-K10Pro-179"         // +0x118..0x127: bleDeviceName (16 B)
    var rawBytes: Data = Data(repeating: 0, count: K10MemoryMap.settingsSize)

    /// 官方 K8.json `keyboard_option` (0..11)
    static let sideKeyNames = [
        "Off", "TX Power", "Monitor", "Channel Scan",
        "VOX", "Emergency Alarm", "FM Radio", "TX 1750",
        "APRS Beacon", "APRS Message", "GPS Positioning", "Bluetooth"
    ]

    static func decode(_ data: Data) -> K10StockSettings {
        guard data.count >= 0x40 else { return K10StockSettings() }
        var s = K10StockSettings()
        s.rawBytes = data
        s.mainVfoB = data[0x00] != 0
        s.squelch = min(9, Int(data[0x01]))
        s.txTotMinutes = min(10, Int(data[0x02]))
        s.voxEnable = data[0x05] != 0
        s.voxLevel = min(9, Int(data[0x06]))
        s.micGain = min(4, Int(data[0x07]))
        s.channelDisplayMode = min(2, Int(data[0x09]))
        s.batterySave = min(4, Int(data[0x0B]))
        s.dualWatch = data[0x0C] != 0
        s.backlightSec = min(11, Int(data[0x0D]))
        s.keyBeep = data[0x10] != 0
        s.sideKey1Short = min(11, Int(data[0x11]))
        s.sideKey1Long = min(11, Int(data[0x12]))
        s.sideKey2Short = min(11, Int(data[0x13]))
        s.sideKey2Long = min(11, Int(data[0x14]))
        s.scanResume = K10ScanResumeMode(rawValue: min(2, Int(data[0x15]))) ?? .carrier
        s.autoKeyLock = data[0x16] != 0
        s.powerOnDisplay = K10PowerOnDisplay(rawValue: min(4, Int(data[0x17]))) ?? .custom
        s.alarmMode = min(1, Int(data[0x18]))
        s.rogerMode = K10RogerMode(rawValue: min(2, Int(data[0x19]))) ?? .off
        s.rpSte = min(10, Int(data[0x1A]))
        s.tailEliminate = data[0x1B] != 0
        s.bleEnable = data[0x1C] != 0
        s.talkBeep = data[0x1D] != 0
        let tzIdx = Int(data.readUInt16LE(at: 0x1E))
        if tzIdx <= 47 {
            s.timeZoneOffset = max(-11, min(12, (tzIdx - 23) / 2))
        }
        s.si4732Enable = data[0x20] != 0
        s.trxBkColor = data[0x21] != 0
        s.radioLanguage = min(1, Int(data[0x23]))
        s.rgbRed = min(100, Int(data[0x24]))
        s.rgbGreen = min(100, Int(data[0x25]))
        s.rgbBlue = min(100, Int(data[0x26]))
        s.gpsEnable = data[0x27] != 0
        s.sbarEnable = data[0x28] != 0
        s.menuTimeoutSec = max(8, min(200, Int(data[0x29])))
        s.sideTone = data[0x2B] != 0
        s.decodeRsp = min(3, Int(data[0x2C]))
        s.sideKey3Short = min(11, Int(data[0x2E]))
        s.sideKey3Long = min(11, Int(data[0x2F]))
        let cw = Int(data.readUInt16LE(at: 0x32))
        s.cwPitchHz = (cw >= 400 && cw <= 1500) ? cw : 800
        if data.count >= 0x108 {
            let w = data.readCString(at: 0xF8, maxLength: 16)
            if !w.isEmpty { s.welcomeText = w }
        }
        if data.count >= 0x128 {
            let bn = data.readCString(at: 0x118, maxLength: 16)
            if !bn.isEmpty { s.bleName = bn }
        }
        return s
    }

    func encode() -> Data {
        var out = rawBytes.count >= K10MemoryMap.settingsSize
            ? Data(rawBytes.prefix(K10MemoryMap.settingsSize))
            : Data(repeating: 0, count: K10MemoryMap.settingsSize)
        out[0x00] = mainVfoB ? 1 : 0
        out[0x01] = UInt8(clamping: squelch)
        out[0x02] = UInt8(clamping: txTotMinutes)
        out[0x05] = voxEnable ? 1 : 0
        out[0x06] = UInt8(clamping: voxLevel)
        out[0x07] = UInt8(clamping: micGain)
        out[0x09] = UInt8(clamping: channelDisplayMode)
        out[0x0B] = UInt8(clamping: batterySave)
        out[0x0C] = dualWatch ? 1 : 0
        out[0x0D] = UInt8(clamping: backlightSec)
        out[0x10] = keyBeep ? 1 : 0
        out[0x11] = UInt8(clamping: min(11, sideKey1Short))
        out[0x12] = UInt8(clamping: min(11, sideKey1Long))
        out[0x13] = UInt8(clamping: min(11, sideKey2Short))
        out[0x14] = UInt8(clamping: min(11, sideKey2Long))
        out[0x15] = UInt8(clamping: scanResume.rawValue)
        out[0x16] = autoKeyLock ? 1 : 0
        out[0x17] = UInt8(clamping: powerOnDisplay.rawValue)
        out[0x18] = UInt8(clamping: alarmMode)
        out[0x19] = UInt8(clamping: rogerMode.rawValue)
        out[0x1A] = UInt8(clamping: rpSte)
        out[0x1B] = tailEliminate ? 1 : 0
        out[0x1C] = bleEnable ? 1 : 0
        out[0x1D] = talkBeep ? 1 : 0
        var tzIdx = UInt16(max(0, min(47, 23 + timeZoneOffset * 2))).littleEndian
        withUnsafeBytes(of: &tzIdx) { out.replaceSubrange(0x1E..<0x20, with: $0) }
        out[0x20] = si4732Enable ? 1 : 0
        out[0x21] = trxBkColor ? 1 : 0
        out[0x23] = UInt8(clamping: radioLanguage)
        out[0x24] = UInt8(clamping: rgbRed)
        out[0x25] = UInt8(clamping: rgbGreen)
        out[0x26] = UInt8(clamping: rgbBlue)
        out[0x27] = gpsEnable ? 1 : 0
        out[0x28] = sbarEnable ? 1 : 0
        out[0x29] = UInt8(clamping: menuTimeoutSec)
        out[0x2B] = sideTone ? 1 : 0
        out[0x2C] = UInt8(clamping: decodeRsp)
        out[0x2E] = UInt8(clamping: min(11, sideKey3Short))
        out[0x2F] = UInt8(clamping: min(11, sideKey3Long))
        var cw = UInt16(clamping: cwPitchHz).littleEndian
        withUnsafeBytes(of: &cw) { out.replaceSubrange(0x32..<0x34, with: $0) }

        var wBytes = Array(welcomeText.prefix(15).utf8)
        while wBytes.count < 16 { wBytes.append(0) }
        out.replaceSubrange(0xF8..<0x108, with: wBytes)

        var bBytes = Array(bleName.prefix(15).utf8)
        while bBytes.count < 16 { bBytes.append(0) }
        out.replaceSubrange(0x118..<0x128, with: bBytes)
        return out
    }
}

// MARK: - Stock APRS Settings (0x01E000, 256 B)

struct K10AprsConfig: Equatable, Codable {
    var enabled: Bool = true                        // 保留（信道级 APRS 开关在 0x000000 +0x3D）
    var posInterSec: Int = 0                        // +0x03: transmit_interval (0..60s)
    var smsAckId: Bool = true                       // +0x04: ack_id
    var posSource: K10AprsPosSource = .gnss         // +0x05: beacon_source (0=GPS, 1=Fixed, 2=BT)
    var rxFilterMask: UInt8 = 0xFF                  // +0x07: filter
    var sideTone: Bool = true                       // +0x08: test_tone
    var fixedChBandwidth: K10Bandwidth = .wide      // +0x09: bandwidth (0=25k, 1=12.5k)
    var fixedChTxPower: K10TxPower = .medium        // +0x0B: power (0=Low, 1=High, 2=Ultra High)
    var preTimeMs: Int = 300                        // +0x0C..0x0D: preCarrierTime (u16 LE ms)
    var ssid: Int = 7                               // +0x0E: self_ssid (0..15)
    var tocallSsid: Int = 7                         // +0x0F: target_ssid (0..15)
    var fixedAlt: Int = 0                           // +0x14..0x17: beaconHeight (m)
    var fixedLat: Double = 0.0                      // +0x18..0x1B: latitude (DDMM.MMMM * 10000)
    var fixedLon: Double = 0.0                      // +0x1C..0x1F: longitude (DDMM.MMMM * 10000)
    var beaconIntervalSec: Int = 0                  // +0x22..0x23: timing_send (u16 LE, 0..7200s)
    var beaconFormat: K10AprsBeaconFormat = .normal // +0x24: beacon_send_format (0=Normal, 1=Mic-E)
    var smsAutoReply: Bool = true                   // +0x25: auto_reply
    var smsReplyDelaySec: Int = 0                   // +0x26: auto_reply_interval (0..60s)
    var callsign: String = "N0CALL"                 // +0x28..0x2F: self_callsign (8 B)
    var tocallCallsign: String = "APRS"             // +0x30..0x37: target_callsign (8 B)
    var path: String = "WIDE1-1,WIDE2-1"            // +0x38..0x6F: APRSPath (56 B)
    var comment: String = "UV-K10 Pro"              // +0x70..0xA7: APRSText (56 B)
    var rawBytes: Data = Data(repeating: 0xFF, count: K10MemoryMap.aprsConfigSize)

    var fullCallsign: String {
        let c = callsign.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return ssid > 0 ? "\(c)-\(ssid)" : c
    }

    private static func fromStockDDMM(_ raw: UInt32) -> Double {
        let deg = Double(raw / 1_000_000)
        let min = Double(raw % 1_000_000) / 10_000.0
        return deg + min / 60.0
    }

    private static func toStockDDMM(_ absDeg: Double) -> UInt32 {
        let d = floor(absDeg)
        let m = (absDeg - d) * 60.0
        let val = d * 1_000_000.0 + m * 10_000.0
        return UInt32(max(0, val.rounded()))
    }

    static func decode(_ data: Data) -> K10AprsConfig {
        guard data.count >= K10MemoryMap.aprsConfigSize else { return K10AprsConfig() }
        var cfg = K10AprsConfig()
        cfg.rawBytes = Data(data.prefix(K10MemoryMap.aprsConfigSize))
        cfg.posInterSec = min(60, Int(data[0x03]))
        cfg.smsAckId = data[0x04] != 0
        cfg.posSource = K10AprsPosSource(rawValue: min(2, Int(data[0x05]))) ?? .gnss
        cfg.rxFilterMask = data[0x07]
        cfg.sideTone = data[0x08] != 0
        cfg.fixedChBandwidth = K10Bandwidth(rawValue: data[0x09] & 1) ?? .wide
        cfg.fixedChTxPower = K10TxPower(rawValue: min(2, data[0x0B])) ?? .medium
        let pre = Int(data.readUInt16LE(at: 0x0C))
        cfg.preTimeMs = pre <= 990 ? pre : 300
        cfg.ssid = data[0x0E] <= 15 ? Int(data[0x0E]) : 7
        cfg.tocallSsid = data[0x0F] <= 15 ? Int(data[0x0F]) : 7

        let altRaw = data.readUInt32LE(at: 0x14)
        cfg.fixedAlt = altRaw < 100_000 ? Int(altRaw) : 0

        let latDDMM = data.readUInt32LE(at: 0x18)
        let lonDDMM = data.readUInt32LE(at: 0x1C)
        if latDDMM <= 90_600_000 && lonDDMM <= 180_600_000 {
            let ns: Double = data[0x20] == UInt8(ascii: "S") ? -1.0 : 1.0
            let ew: Double = data[0x21] == UInt8(ascii: "W") ? -1.0 : 1.0
            cfg.fixedLat = fromStockDDMM(latDDMM) * ns
            cfg.fixedLon = fromStockDDMM(lonDDMM) * ew
        }

        let iv = data.readUInt16LE(at: 0x22)
        cfg.beaconIntervalSec = iv == 0xFFFF ? 0 : min(7200, Int(iv))
        cfg.beaconFormat = K10AprsBeaconFormat(rawValue: min(1, Int(data[0x24]))) ?? .normal
        cfg.smsAutoReply = data[0x25] != 0
        cfg.smsReplyDelaySec = min(60, Int(data[0x26]))

        let call = data.readCString(at: 0x28, maxLength: 8)
        if !call.isEmpty { cfg.callsign = call }
        let tocall = data.readCString(at: 0x30, maxLength: 8)
        if !tocall.isEmpty { cfg.tocallCallsign = tocall }
        cfg.path = data.readCString(at: 0x38, maxLength: 56)
        cfg.comment = data.readCString(at: 0x70, maxLength: 56)
        return cfg
    }

    func encode() -> Data {
        var out = rawBytes.count == K10MemoryMap.aprsConfigSize
            ? rawBytes
            : Data(repeating: 0, count: K10MemoryMap.aprsConfigSize)

        out[0x03] = UInt8(clamping: min(60, posInterSec))
        out[0x04] = smsAckId ? 1 : 0
        out[0x05] = UInt8(clamping: posSource.rawValue)
        if out[0x06] == 0xFF || out[0x06] == 0x00 { out[0x06] = 0x49 } // default icon 'I'
        out[0x07] = rxFilterMask
        out[0x08] = sideTone ? 1 : 0
        out[0x09] = fixedChBandwidth.rawValue
        out[0x0B] = fixedChTxPower.rawValue
        var pre = UInt16(clamping: max(30, min(990, preTimeMs))).littleEndian
        withUnsafeBytes(of: &pre) { out.replaceSubrange(0x0C..<0x0E, with: $0) }
        out[0x0E] = UInt8(clamping: min(15, ssid))
        out[0x0F] = UInt8(clamping: min(15, tocallSsid))

        var altU32 = UInt32(max(0, fixedAlt)).littleEndian
        var latDDMM = Self.toStockDDMM(abs(fixedLat)).littleEndian
        var lonDDMM = Self.toStockDDMM(abs(fixedLon)).littleEndian
        withUnsafeBytes(of: &altU32) { out.replaceSubrange(0x14..<0x18, with: $0) }
        withUnsafeBytes(of: &latDDMM) { out.replaceSubrange(0x18..<0x1C, with: $0) }
        withUnsafeBytes(of: &lonDDMM) { out.replaceSubrange(0x1C..<0x20, with: $0) }
        out[0x20] = fixedLat >= 0 ? UInt8(ascii: "N") : UInt8(ascii: "S")
        out[0x21] = fixedLon >= 0 ? UInt8(ascii: "E") : UInt8(ascii: "W")

        var iv = UInt16(clamping: min(7200, beaconIntervalSec)).littleEndian
        withUnsafeBytes(of: &iv) { out.replaceSubrange(0x22..<0x24, with: $0) }
        out[0x24] = UInt8(clamping: beaconFormat.rawValue)
        out[0x25] = smsAutoReply ? 1 : 0
        out[0x26] = UInt8(clamping: min(60, smsReplyDelaySec))

        var callBytes = Array(callsign.uppercased().prefix(7).utf8)
        while callBytes.count < 8 { callBytes.append(0) }
        out.replaceSubrange(0x28..<0x30, with: callBytes)

        var tocallBytes = Array(tocallCallsign.uppercased().prefix(7).utf8)
        while tocallBytes.count < 8 { tocallBytes.append(0) }
        out.replaceSubrange(0x30..<0x38, with: tocallBytes)

        var pathBytes = Array(path.uppercased().prefix(55).utf8)
        while pathBytes.count < 56 { pathBytes.append(0) }
        out.replaceSubrange(0x38..<0x70, with: pathBytes)

        var cmntBytes = Array(comment.prefix(55).utf8)
        while cmntBytes.count < 56 { cmntBytes.append(0) }
        out.replaceSubrange(0x70..<0xA8, with: cmntBytes)

        return out
    }
}
