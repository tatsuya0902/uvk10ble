import SwiftUI
import UniformTypeIdentifiers
import CryptoKit

/// 通用二进制文件导出器（用于频道 .bin、校准 4KB .bin、整片 2MB .bin、设置 .json）
struct BinaryBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data, .json, .plainText] }

    var data: Data

    init(data: Data = Data()) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// 原厂设置离线备份包（合并 0x013000 系统设置 + 0x01E000 APRS 设置）
struct K10SettingsBackupBundle: Codable {
    let version: Int
    let exportedAt: Date
    let firmwareVersion: String
    let stockSettings: K10StockSettings
    let aprsConfig: K10AprsConfig
}

enum K10BackupCodec {
    static func sha256Hex(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func dateStamp() -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd_HHmm"
        return df.string(from: Date())
    }

    // MARK: - Channel Binary (64 B × N)
    static func encodeChannelsBinary(_ channels: [K10Channel]) -> Data {
        let sorted = channels.sorted { $0.index < $1.index }
        let maxIdx = sorted.last?.index ?? -1
        let count = max(0, maxIdx + 1)
        var out = Data(repeating: 0xFF, count: count * K10MemoryMap.channelRecordSize)
        for ch in sorted where ch.index >= 0 && ch.index < K10MemoryMap.maxChannels {
            let start = ch.index * K10MemoryMap.channelRecordSize
            out.replaceSubrange(start..<(start + K10MemoryMap.channelRecordSize), with: ch.encode())
        }
        return out
    }

    static func decodeChannelsBinary(_ data: Data) -> [K10Channel] {
        let count = min(K10MemoryMap.maxChannels, data.count / K10MemoryMap.channelRecordSize)
        var out: [K10Channel] = []
        out.reserveCapacity(count)
        for i in 0..<count {
            let start = i * K10MemoryMap.channelRecordSize
            let rec = data.subdata(in: start..<(start + K10MemoryMap.channelRecordSize))
            out.append(K10Channel.decode(index: i, raw: rec))
        }
        return out
    }

    // MARK: - Channel CSV (离线编辑 / 导入导出)
    static func encodeChannelsCSV(_ channels: [K10Channel]) -> Data {
        var lines: [String] = ["Index,Name,RxMHz,OffsetMHz,OffsetDir,RxCTCSS,TxCTCSS,Power,Bandwidth,Modulation"]
        for ch in channels.sorted(by: { $0.index < $1.index }) where !ch.isEmpty {
            let safeName = ch.name.replacingOccurrences(of: ",", with: " ")
            let dirStr = ch.offsetDir == .plus ? "+" : (ch.offsetDir == .minus ? "-" : "NONE")
            let pwrStr = ch.txPower == .low ? "L" : (ch.txPower == .medium ? "M" : "H")
            let bwStr = ch.bandwidth == .wide ? "25k" : "12.5k"
            let rxCt = ch.rxCtcssTenths > 0 ? String(format: "%.1f", Double(ch.rxCtcssTenths) / 10.0) : ""
            let txCt = ch.txCtcssTenths > 0 ? String(format: "%.1f", Double(ch.txCtcssTenths) / 10.0) : ""
            lines.append(String(format: "%d,%@,%.5f,%.5f,%@,%@,%@,%@,%@,%@",
                                ch.index + 1, safeName, ch.rxFreqMHz, ch.txOffsetMHz,
                                dirStr, rxCt, txCt, pwrStr, bwStr, ch.modulation.label))
        }
        return Data(lines.joined(separator: "\n").utf8)
    }

    static func decodeChannelsCSV(_ data: Data) -> [K10Channel] {
        guard let text = String(data: data, encoding: .utf8) else { return [] }
        let rows = text.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        var out: [K10Channel] = []
        for (lineIdx, row) in rows.enumerated() {
            let cols = row.split(separator: ",", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            if lineIdx == 0 && cols.first?.lowercased() == "index" { continue }
            guard cols.count >= 3, let chNum = Int(cols[0]), chNum >= 1, chNum <= K10MemoryMap.maxChannels,
                  let rxMHz = Double(cols[2]) else { continue }
            var ch = K10Channel.empty(index: chNum - 1)
            ch.name = String(cols[1].prefix(16))
            ch.rxFreqMHz = rxMHz
            if cols.count > 3, let off = Double(cols[3]) { ch.txOffsetMHz = off }
            if cols.count > 4 {
                switch cols[4].uppercased() {
                case "+": ch.offsetDir = .plus
                case "-": ch.offsetDir = .minus
                default:  ch.offsetDir = .none
                }
            }
            if cols.count > 5, let rct = Double(cols[5]) { ch.rxCtcssTenths = UInt16(max(0, (rct * 10.0).rounded())) }
            if cols.count > 6, let tct = Double(cols[6]) { ch.txCtcssTenths = UInt16(max(0, (tct * 10.0).rounded())) }
            if cols.count > 7 {
                switch cols[7].uppercased() {
                case "L", "LOW": ch.txPower = .low
                case "M", "MID": ch.txPower = .medium
                default:         ch.txPower = .high
                }
            }
            if cols.count > 8 {
                ch.bandwidth = cols[8].contains("12") ? .narrow : .wide
            }
            if cols.count > 9 {
                switch cols[9].uppercased() {
                case "AM":  ch.modulation = .am
                case "USB": ch.modulation = .usb
                default:    ch.modulation = .fm
                }
            }
            out.append(ch)
        }
        return out
    }
}
