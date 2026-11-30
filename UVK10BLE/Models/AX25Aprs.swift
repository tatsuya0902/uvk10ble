import Foundation
import CoreLocation
import UIKit

/// 官方 aprs.fi / hessu/aprs-symbols 精灵图裁剪器（与 KAPRS 同一逻辑：16×6 的 48×48 单元格）
enum AprsSymbolSprites {
    private static let cell = 48
    private static let cols = 16
    private static let codeMin = 33     // '!'
    private static let codeMax = 126    // '~'
    private static let fallback = 46    // '.'

    private static let primary: CGImage? = loadSheet("aprs-symbols-primary")
    private static let alternate: CGImage? = loadSheet("aprs-symbols-alternate")
    private static var cache: [Int: UIImage] = [:]

    private static func loadSheet(_ name: String) -> CGImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png"),
              let data = try? Data(contentsOf: url),
              let img = UIImage(data: data) else { return nil }
        return img.cgImage
    }

    static func image(table: String?, code: String?) -> UIImage? {
        let tblChar = (table?.first) ?? "/"
        let codeChar = (code?.first) ?? "."
        var c = Int(codeChar.asciiValue ?? UInt8(fallback))
        if c < codeMin || c > codeMax { c = fallback }
        let tableIdx = (tblChar == "/") ? 0 : 1
        let key = tableIdx * 1000 + c
        if let cached = cache[key] { return cached }
        guard let sheet = (tableIdx == 0 ? primary : alternate) else { return nil }
        let index = c - codeMin
        let rect = CGRect(x: (index % cols) * cell, y: (index / cols) * cell, width: cell, height: cell)
        guard let cg = sheet.cropping(to: rect) else { return nil }
        let img = UIImage(cgImage: cg)
        cache[key] = img
        return img
    }
}

enum AprsPacketType: String, Codable, CaseIterable {
    case position = "POS"
    case message  = "MSG"
    case weather  = "WX"
    case object   = "OBJ"
    case status   = "STAT"
    case other    = "RAW"
}

struct AprsPacket: Identifiable, Codable, Equatable {
    let id: UUID
    let timestamp: Date
    let direction: Direction
    let source: String
    let destination: String
    let path: String
    let info: String
    let type: AprsPacketType
    let latitude: Double?
    let longitude: Double?
    let symbolTable: CharacterCodable?
    let symbolCode: CharacterCodable?
    let comment: String
    let messageTo: String?
    let messageText: String?
    let messageId: String?
    var objectName: String? = nil

    enum Direction: String, Codable {
        case rx = "RX"
        case tx = "TX"
        case net = "NET"
    }

    /// 地图展示名称：Object/Item 优先显示对象名，否则显示源呼号
    var mapDisplayName: String {
        if let obj = objectName, !obj.isEmpty { return obj }
        return source
    }

    var tnc2Line: String {
        path.isEmpty ? "\(source)>\(destination):\(info)" : "\(source)>\(destination),\(path):\(info)"
    }
}

struct CharacterCodable: Codable, Equatable {
    let value: String
    init(_ s: String) { self.value = String(s.prefix(1)) }
}

/// 标准 APRS 1.01 / 1.2 图标几何形状（参照 aprs.org/symbols/symbolsX.txt）
enum AprsSymbolShape: String, Equatable {
    case circle
    case diamond   // Gateway / iGate (\&, I&, L&, R&, D&) & ARRL (\a)
    case star      // Digipeater (/#, \#, S#, W#, L#, 1#)
    case triangle  // Red Triangle (\n, /\)
    case wx        // Weather Station (/_ , \_)
}

/// APRS 数据包符号 (symbolTable + symbolCode) 到地图图标、形状与颜色的映射
/// 依据官方 APRS 1.01 / 1.2 符号表定义 (aprs.org/symbols/symbolsX.txt)
struct AprsSymbolStyle: Equatable {
    let sfSymbol: String
    let colorName: String   // "blue", "green", "orange", "red", "purple", "cyan", "teal", "indigo", "brown", "pink", "gray", "black"
    let shape: AprsSymbolShape
    let overlay: String?    // 备用表叠加字符（如 I&, L#, R& 中的 I / L / R）
    let codeText: String    // 原始双字符符号码（如 "/>", "/-", "I&"）

    static func resolve(table: String?, code: String?, isRF: Bool) -> AprsSymbolStyle {
        let tbl = table ?? "/"
        let c = code ?? ""
        let raw = "\(tbl)\(c)"
        let isPrimary = (tbl == "/")
        let overlayChar: String? = (!isPrimary && tbl != "\\" && !tbl.isEmpty) ? tbl : nil

        if isPrimary {
            switch c {
            // 0x21..0x2F
            case "!": return AprsSymbolStyle(sfSymbol: "shield.fill", colorName: "blue", shape: .circle, overlay: nil, codeText: raw) // Police, Sheriff
            case "#": return AprsSymbolStyle(sfSymbol: "star.fill", colorName: "green", shape: .star, overlay: nil, codeText: raw) // Digipeater (Green Star)
            case "$": return AprsSymbolStyle(sfSymbol: "iphone", colorName: "blue", shape: .circle, overlay: nil, codeText: raw) // Phone
            case "%": return AprsSymbolStyle(sfSymbol: "antenna.radiowaves.left.and.right", colorName: "indigo", shape: .circle, overlay: nil, codeText: raw) // DX Cluster
            case "&": return AprsSymbolStyle(sfSymbol: "diamond.fill", colorName: "black", shape: .diamond, overlay: "H", codeText: raw) // HF Gateway
            case "'": return AprsSymbolStyle(sfSymbol: "airplane", colorName: "blue", shape: .circle, overlay: nil, codeText: raw) // Small Aircraft
            case "(": return AprsSymbolStyle(sfSymbol: "antenna.radiowaves.left.and.right", colorName: "purple", shape: .circle, overlay: nil, codeText: raw) // Mobile Satellite Station
            case ")": return AprsSymbolStyle(sfSymbol: "figure.roll", colorName: "blue", shape: .circle, overlay: nil, codeText: raw) // Wheelchair
            case "*": return AprsSymbolStyle(sfSymbol: "snowflake", colorName: "cyan", shape: .circle, overlay: nil, codeText: raw) // Snowmobile
            case "+": return AprsSymbolStyle(sfSymbol: "cross.fill", colorName: "red", shape: .circle, overlay: nil, codeText: raw) // Red Cross
            case ",": return AprsSymbolStyle(sfSymbol: "tent.fill", colorName: "green", shape: .circle, overlay: nil, codeText: raw) // Boy Scouts
            case "-": return AprsSymbolStyle(sfSymbol: "house.fill", colorName: "green", shape: .circle, overlay: nil, codeText: raw) // House QTH (VHF)
            case ".": return AprsSymbolStyle(sfSymbol: "xmark", colorName: "red", shape: .circle, overlay: nil, codeText: raw) // Red X
            case "/": return AprsSymbolStyle(sfSymbol: "circle.fill", colorName: "red", shape: .circle, overlay: nil, codeText: raw) // Red Dot
            // 0x30..0x39 Numbered Circles
            case "0"..."9": return AprsSymbolStyle(sfSymbol: "\(c).circle.fill", colorName: "blue", shape: .circle, overlay: nil, codeText: raw)
            // 0x3A..0x40
            case ":": return AprsSymbolStyle(sfSymbol: "flame.fill", colorName: "red", shape: .circle, overlay: nil, codeText: raw) // Fire
            case ";": return AprsSymbolStyle(sfSymbol: "tent.fill", colorName: "green", shape: .circle, overlay: nil, codeText: raw) // Campground
            case "<": return AprsSymbolStyle(sfSymbol: "scooter", colorName: "orange", shape: .circle, overlay: nil, codeText: raw) // Motorcycle
            case "=": return AprsSymbolStyle(sfSymbol: "tram.fill", colorName: "gray", shape: .circle, overlay: nil, codeText: raw) // Railroad Engine
            case ">": return AprsSymbolStyle(sfSymbol: "car.fill", colorName: "blue", shape: .circle, overlay: nil, codeText: raw) // Car
            case "?": return AprsSymbolStyle(sfSymbol: "server.rack", colorName: "indigo", shape: .circle, overlay: nil, codeText: raw) // File Server
            case "@": return AprsSymbolStyle(sfSymbol: "hurricane", colorName: "red", shape: .circle, overlay: nil, codeText: raw) // Hurricane Future Predict
            // 0x41..0x5A
            case "A": return AprsSymbolStyle(sfSymbol: "cross.case.fill", colorName: "red", shape: .circle, overlay: nil, codeText: raw) // Aid Station
            case "B": return AprsSymbolStyle(sfSymbol: "tray.full.fill", colorName: "indigo", shape: .circle, overlay: nil, codeText: raw) // BBS / PBBS
            case "C": return AprsSymbolStyle(sfSymbol: "ferry.fill", colorName: "cyan", shape: .circle, overlay: nil, codeText: raw) // Canoe
            case "E": return AprsSymbolStyle(sfSymbol: "eye.fill", colorName: "teal", shape: .circle, overlay: nil, codeText: raw) // Eyeball
            case "F": return AprsSymbolStyle(sfSymbol: "gearshape.2.fill", colorName: "brown", shape: .circle, overlay: nil, codeText: raw) // Tractor
            case "G": return AprsSymbolStyle(sfSymbol: "square.grid.3x3", colorName: "gray", shape: .circle, overlay: nil, codeText: raw) // Grid Square
            case "H": return AprsSymbolStyle(sfSymbol: "bed.double.fill", colorName: "blue", shape: .circle, overlay: nil, codeText: raw) // Hotel
            case "I": return AprsSymbolStyle(sfSymbol: "globe", colorName: "blue", shape: .circle, overlay: nil, codeText: raw) // TCP/IP Network Station
            case "K": return AprsSymbolStyle(sfSymbol: "graduationcap.fill", colorName: "brown", shape: .circle, overlay: nil, codeText: raw) // School
            case "L", "M", "Z": return AprsSymbolStyle(sfSymbol: "desktopcomputer", colorName: "blue", shape: .circle, overlay: nil, codeText: raw) // PC / Mac / WinAPRS
            case "N": return AprsSymbolStyle(sfSymbol: "envelope.fill", colorName: "indigo", shape: .circle, overlay: nil, codeText: raw) // NTS Station
            case "O": return AprsSymbolStyle(sfSymbol: "balloon.fill", colorName: "pink", shape: .circle, overlay: nil, codeText: raw) // Balloon
            case "P": return AprsSymbolStyle(sfSymbol: "shield.fill", colorName: "blue", shape: .circle, overlay: nil, codeText: raw) // Police
            case "R": return AprsSymbolStyle(sfSymbol: "bus.doubledecker.fill", colorName: "purple", shape: .circle, overlay: nil, codeText: raw) // RV
            case "S": return AprsSymbolStyle(sfSymbol: "sparkles", colorName: "purple", shape: .circle, overlay: nil, codeText: raw) // Shuttle / Space
            case "T": return AprsSymbolStyle(sfSymbol: "photo.tv", colorName: "purple", shape: .circle, overlay: nil, codeText: raw) // SSTV
            case "U": return AprsSymbolStyle(sfSymbol: "bus.fill", colorName: "orange", shape: .circle, overlay: nil, codeText: raw) // Bus
            case "V": return AprsSymbolStyle(sfSymbol: "tv.fill", colorName: "purple", shape: .circle, overlay: nil, codeText: raw) // ATV
            case "W": return AprsSymbolStyle(sfSymbol: "cloud.sun.rain.fill", colorName: "cyan", shape: .circle, overlay: nil, codeText: raw) // NWS Site
            case "X": return AprsSymbolStyle(sfSymbol: "airplane", colorName: "indigo", shape: .circle, overlay: nil, codeText: raw) // Helicopter
            case "Y": return AprsSymbolStyle(sfSymbol: "sailboat.fill", colorName: "cyan", shape: .circle, overlay: nil, codeText: raw) // Yacht / Sailboat
            // 0x5B..0x60
            case "[": return AprsSymbolStyle(sfSymbol: "figure.walk", colorName: "teal", shape: .circle, overlay: nil, codeText: raw) // Human / Jogger / Runner
            case "\\": return AprsSymbolStyle(sfSymbol: "triangle.fill", colorName: "orange", shape: .triangle, overlay: nil, codeText: raw) // Triangle (DF)
            case "]": return AprsSymbolStyle(sfSymbol: "envelope.badge.fill", colorName: "blue", shape: .circle, overlay: nil, codeText: raw) // Mail / PBBS
            case "^": return AprsSymbolStyle(sfSymbol: "airplane", colorName: "blue", shape: .circle, overlay: nil, codeText: raw) // Large Aircraft
            case "_": return AprsSymbolStyle(sfSymbol: "cloud.sun.fill", colorName: "cyan", shape: .wx, overlay: nil, codeText: raw) // Weather Station (Blue WX)
            case "`": return AprsSymbolStyle(sfSymbol: "antenna.radiowaves.left.and.right", colorName: "purple", shape: .circle, overlay: nil, codeText: raw) // Dish Antenna
            // 0x61..0x7A
            case "a": return AprsSymbolStyle(sfSymbol: "staroflife.fill", colorName: "red", shape: .circle, overlay: nil, codeText: raw) // Ambulance
            case "b": return AprsSymbolStyle(sfSymbol: "bicycle", colorName: "teal", shape: .circle, overlay: nil, codeText: raw) // Bicycle
            case "c": return AprsSymbolStyle(sfSymbol: "flag.fill", colorName: "orange", shape: .circle, overlay: nil, codeText: raw) // Incident Command Post
            case "d", "f": return AprsSymbolStyle(sfSymbol: "flame.fill", colorName: "red", shape: .circle, overlay: nil, codeText: raw) // Fire Dept / Fire Truck
            case "e": return AprsSymbolStyle(sfSymbol: "figure.equestrian.sports", colorName: "brown", shape: .circle, overlay: nil, codeText: raw) // Horse
            case "g": return AprsSymbolStyle(sfSymbol: "airplane", colorName: "teal", shape: .circle, overlay: nil, codeText: raw) // Glider
            case "h": return AprsSymbolStyle(sfSymbol: "cross.case.fill", colorName: "red", shape: .circle, overlay: nil, codeText: raw) // Hospital
            case "i": return AprsSymbolStyle(sfSymbol: "water.waves", colorName: "cyan", shape: .circle, overlay: nil, codeText: raw) // IOTA
            case "j": return AprsSymbolStyle(sfSymbol: "car.2.fill", colorName: "indigo", shape: .circle, overlay: nil, codeText: raw) // Jeep
            case "k": return AprsSymbolStyle(sfSymbol: "box.truck.fill", colorName: "indigo", shape: .circle, overlay: nil, codeText: raw) // Truck
            case "l": return AprsSymbolStyle(sfSymbol: "laptopcomputer", colorName: "blue", shape: .circle, overlay: nil, codeText: raw) // Laptop
            case "m": return AprsSymbolStyle(sfSymbol: "dot.radiowaves.up.forward", colorName: "orange", shape: .circle, overlay: nil, codeText: raw) // Mic-E Repeater
            case "n": return AprsSymbolStyle(sfSymbol: "circle.grid.cross.fill", colorName: "black", shape: .circle, overlay: nil, codeText: raw) // Node
            case "o": return AprsSymbolStyle(sfSymbol: "building.columns.fill", colorName: "orange", shape: .circle, overlay: nil, codeText: raw) // EOC
            case "p": return AprsSymbolStyle(sfSymbol: "pawprint.fill", colorName: "brown", shape: .circle, overlay: nil, codeText: raw) // Rover (Dog)
            case "r": return AprsSymbolStyle(sfSymbol: "dot.radiowaves.up.forward", colorName: "orange", shape: .circle, overlay: nil, codeText: raw) // Repeater / Antenna Tower
            case "s": return AprsSymbolStyle(sfSymbol: "ferry.fill", colorName: "cyan", shape: .circle, overlay: nil, codeText: raw) // Ship / Power Boat
            case "t": return AprsSymbolStyle(sfSymbol: "fuelpump.fill", colorName: "brown", shape: .circle, overlay: nil, codeText: raw) // Truck Stop
            case "u": return AprsSymbolStyle(sfSymbol: "truck.box.fill", colorName: "indigo", shape: .circle, overlay: nil, codeText: raw) // Truck (18-wheeler)
            case "v": return AprsSymbolStyle(sfSymbol: "car.side.fill", colorName: "purple", shape: .circle, overlay: nil, codeText: raw) // Van
            case "w": return AprsSymbolStyle(sfSymbol: "drop.fill", colorName: "cyan", shape: .circle, overlay: nil, codeText: raw) // Water Station
            case "x": return AprsSymbolStyle(sfSymbol: "terminal.fill", colorName: "gray", shape: .circle, overlay: nil, codeText: raw) // X-APRS (Unix)
            case "y": return AprsSymbolStyle(sfSymbol: "house.and.flag.fill", colorName: "green", shape: .circle, overlay: nil, codeText: raw) // House QTH w/ Yagi
            default: break
            }
        } else {
            // Alternate table (\) & Overlay symbols (A-Z, 0-9)
            switch c {
            case "#": return AprsSymbolStyle(sfSymbol: "star.fill", colorName: "green", shape: .star, overlay: overlayChar, codeText: raw) // Digipeater + overlay (1#, S#, W#, L#)
            case "&": return AprsSymbolStyle(sfSymbol: "diamond.fill", colorName: "black", shape: .diamond, overlay: overlayChar, codeText: raw) // Gateway / iGate (I&, L&, R&, D&, T&)
            case "a": return AprsSymbolStyle(sfSymbol: "diamond.fill", colorName: "red", shape: .diamond, overlay: overlayChar, codeText: raw) // ARRL / Red Diamond + overlay
            case "n": return AprsSymbolStyle(sfSymbol: "triangle.fill", colorName: "red", shape: .triangle, overlay: overlayChar, codeText: raw) // Red Triangle + overlay
            case "c": return AprsSymbolStyle(sfSymbol: "triangle.fill", colorName: "orange", shape: .triangle, overlay: overlayChar, codeText: raw) // CD / RACES Triangle
            case "_": return AprsSymbolStyle(sfSymbol: "cloud.sun.fill", colorName: "cyan", shape: .wx, overlay: overlayChar, codeText: raw) // Weather Site + overlay
            case "W": return AprsSymbolStyle(sfSymbol: "cloud.bolt.rain.fill", colorName: "cyan", shape: .wx, overlay: overlayChar, codeText: raw) // NWS Site + overlay
            case "S": return AprsSymbolStyle(sfSymbol: "sparkles", colorName: "purple", shape: .circle, overlay: overlayChar, codeText: raw) // Satellite / Pacsat
            case ">": return AprsSymbolStyle(sfSymbol: "car.fill", colorName: "blue", shape: .circle, overlay: overlayChar, codeText: raw) // Car + overlay
            case "k": return AprsSymbolStyle(sfSymbol: "car.2.fill", colorName: "indigo", shape: .circle, overlay: overlayChar, codeText: raw) // 4x4 / SUV + overlay
            case "u": return AprsSymbolStyle(sfSymbol: "truck.box.fill", colorName: "indigo", shape: .circle, overlay: overlayChar, codeText: raw) // Truck + overlay
            case "v": return AprsSymbolStyle(sfSymbol: "car.side.fill", colorName: "purple", shape: .circle, overlay: overlayChar, codeText: raw) // Van + overlay
            case "^": return AprsSymbolStyle(sfSymbol: "airplane", colorName: "blue", shape: .circle, overlay: overlayChar, codeText: raw) // Aircraft + overlay
            case "-": return AprsSymbolStyle(sfSymbol: "house.fill", colorName: "green", shape: .circle, overlay: overlayChar, codeText: raw) // House HF / QTH + overlay
            case "K": return AprsSymbolStyle(sfSymbol: "radio.fill", colorName: "orange", shape: .circle, overlay: overlayChar, codeText: raw) // Kenwood HT
            case "h": return AprsSymbolStyle(sfSymbol: "cart.fill", colorName: "brown", shape: .circle, overlay: overlayChar, codeText: raw) // Store / Hamfest
            case "o": return AprsSymbolStyle(sfSymbol: "circle.fill", colorName: "orange", shape: .circle, overlay: overlayChar, codeText: raw) // Small Circle
            case "r": return AprsSymbolStyle(sfSymbol: "dot.radiowaves.up.forward", colorName: "orange", shape: .circle, overlay: overlayChar, codeText: raw) // Restrooms / Repeater
            case "s": return AprsSymbolStyle(sfSymbol: "ferry.fill", colorName: "cyan", shape: .circle, overlay: overlayChar, codeText: raw) // Ship / Boat + overlay
            case "8": return AprsSymbolStyle(sfSymbol: "wifi", colorName: "blue", shape: .circle, overlay: overlayChar, codeText: raw) // 802.11 WiFi Node
            case "9": return AprsSymbolStyle(sfSymbol: "fuelpump.fill", colorName: "blue", shape: .circle, overlay: overlayChar, codeText: raw) // Gas Station
            case ";": return AprsSymbolStyle(sfSymbol: "tree.fill", colorName: "green", shape: .circle, overlay: overlayChar, codeText: raw) // Park / Picnic Area
            case "P": return AprsSymbolStyle(sfSymbol: "parkingsign.circle.fill", colorName: "blue", shape: .circle, overlay: overlayChar, codeText: raw) // Parking
            case "R": return AprsSymbolStyle(sfSymbol: "fork.knife", colorName: "orange", shape: .circle, overlay: overlayChar, codeText: raw) // Restaurant
            case "O": return AprsSymbolStyle(sfSymbol: "balloon.fill", colorName: "pink", shape: .circle, overlay: overlayChar, codeText: raw) // Rocket / Balloon
            case "[": return AprsSymbolStyle(sfSymbol: "figure.walk", colorName: "teal", shape: .circle, overlay: overlayChar, codeText: raw) // Human + overlay
            case ".": return AprsSymbolStyle(sfSymbol: "questionmark.circle.fill", colorName: "red", shape: .circle, overlay: overlayChar, codeText: raw) // Ambiguous / Question
            case "/": return AprsSymbolStyle(sfSymbol: "mappin.circle.fill", colorName: "red", shape: .circle, overlay: overlayChar, codeText: raw) // Waypoint
            case "I": return AprsSymbolStyle(sfSymbol: "cloud.rain.fill", colorName: "cyan", shape: .circle, overlay: overlayChar, codeText: raw) // Rain Shower
            case "J": return AprsSymbolStyle(sfSymbol: "bolt.fill", colorName: "orange", shape: .circle, overlay: overlayChar, codeText: raw) // Lightning
            case "L": return AprsSymbolStyle(sfSymbol: "light.beacon.max.fill", colorName: "orange", shape: .circle, overlay: overlayChar, codeText: raw) // Lighthouse
            case "T": return AprsSymbolStyle(sfSymbol: "cloud.bolt.fill", colorName: "purple", shape: .circle, overlay: overlayChar, codeText: raw) // Thunderstorm
            case "t": return AprsSymbolStyle(sfSymbol: "tornado", colorName: "red", shape: .circle, overlay: overlayChar, codeText: raw) // Tornado
            case "y": return AprsSymbolStyle(sfSymbol: "exclamationmark.triangle.fill", colorName: "orange", shape: .circle, overlay: overlayChar, codeText: raw) // Skywarn
            default: break
            }
        }
        return AprsSymbolStyle(
            sfSymbol: isRF ? "antenna.radiowaves.left.and.right" : "mappin.circle.fill",
            colorName: isRF ? "orange" : "blue",
            shape: .circle,
            overlay: overlayChar,
            codeText: raw.isEmpty ? "/." : raw
        )
    }
}

/// AX.25 UI 帧（无 FCS）与 APRS 报文编解码器（对接原厂 0x02DD 发射 / 0x02E1 接收）
enum AX25Aprs {
    static let defaultDest = "APK10P"

    // MARK: - Decode AX.25 UI Frame (without FCS)
    static func decodeAX25(_ frame: Data, timestamp: Date = Date(), direction: AprsPacket.Direction = .rx) -> AprsPacket? {
        guard frame.count >= 16 else { return nil }
        let dst = decodeAddress(frame, offset: 0)
        let src = decodeAddress(frame, offset: 7)

        var pos = 14
        var digis: [String] = []
        if (frame[13] & 0x01) == 0 {
            while pos + 7 <= frame.count {
                let d = decodeAddress(frame, offset: pos)
                let repeated = (frame[pos + 6] & 0x80) != 0
                digis.append(repeated ? "\(d)*" : d)
                let isLast = (frame[pos + 6] & 0x01) != 0
                pos += 7
                if isLast { break }
            }
        }
        // Skip Control (0x03) and PID (0xF0)
        pos += 2
        guard pos <= frame.count else { return nil }

        let infoData = frame.subdata(in: pos..<frame.count)
        let info = String(bytes: infoData.map { ($0 >= 32 && $0 <= 126) ? $0 : 46 }, encoding: .ascii) ?? ""
        return parseAprsInfo(
            source: src,
            destination: dst,
            path: digis.joined(separator: ","),
            info: info,
            timestamp: timestamp,
            direction: direction
        )
    }

    // MARK: - Parse TNC2 Line from APRS-IS ("SRC>DST,PATH:info")
    static func parseTnc2Line(_ line: String, timestamp: Date = Date(), direction: AprsPacket.Direction = .net) -> AprsPacket? {
        guard !line.hasPrefix("#"),
              let gt = line.firstIndex(of: ">"),
              let colon = line.firstIndex(of: ":"),
              gt < colon else { return nil }
        let src = String(line[..<gt]).trimmingCharacters(in: .whitespaces)
        let header = line[line.index(after: gt)..<colon]
        let parts = header.split(separator: ",", maxSplits: 1)
        guard let dstSub = parts.first, !src.isEmpty else { return nil }
        let dst = String(dstSub)
        let path = parts.count > 1 ? String(parts[1]) : ""
        let info = String(line[line.index(after: colon)...])
        guard !info.isEmpty else { return nil }
        return parseAprsInfo(source: src, destination: dst, path: path, info: info, timestamp: timestamp, direction: direction)
    }

    // MARK: - Encode AX.25 UI Frame (without FCS)
    static func encodeAX25(source: String, destination: String = defaultDest, path: String = "WIDE1-1,WIDE2-1", info: String) -> Data {
        var digis = path
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
            .filter { !$0.isEmpty }
        if digis.count > 4 { digis = Array(digis.prefix(4)) }

        var out = Data()
        out.append(encodeAddress(destination, isLast: false))
        out.append(encodeAddress(source, isLast: digis.isEmpty))
        for (idx, digi) in digis.enumerated() {
            out.append(encodeAddress(digi, isLast: idx == digis.count - 1))
        }
        out.append(contentsOf: [0x03, 0xF0]) // UI frame, no layer 3
        out.append(Data(info.utf8))
        return out
    }

    // MARK: - Build APRS Position / Message Info Strings
    static func buildPositionInfo(lat: Double, lon: Double, symbolTable: String = "/", symbolCode: String = "[", comment: String = "") -> String {
        let latStr = formatAprsLat(lat)
        let lonStr = formatAprsLon(lon)
        let tbl = symbolTable.isEmpty ? "/" : String(symbolTable.prefix(1))
        let code = symbolCode.isEmpty ? "[" : String(symbolCode.prefix(1))
        return "!\(latStr)\(tbl)\(lonStr)\(code)\(comment)"
    }

    static func buildMessageInfo(to addressee: String, text: String, msgId: String? = nil) -> String {
        let padded = addressee.uppercased().padding(toLength: 9, withPad: " ", startingAt: 0)
        let cleanText = text.replacingOccurrences(of: "{", with: "(").replacingOccurrences(of: "|", with: "/").replacingOccurrences(of: "~", with: "-")
        if let mid = msgId, !mid.isEmpty {
            return ":\(padded):\(cleanText){\(mid.prefix(5))"
        }
        return ":\(padded):\(cleanText)"
    }

    // MARK: - Parse APRS Info Field
    static func parseAprsInfo(source: String, destination: String, path: String, info: String,
                              timestamp: Date = Date(), direction: AprsPacket.Direction = .rx) -> AprsPacket {
        guard let first = info.first else {
            return AprsPacket(id: UUID(), timestamp: timestamp, direction: direction, source: source,
                              destination: destination, path: path, info: info, type: .other,
                              latitude: nil, longitude: nil, symbolTable: nil, symbolCode: nil,
                              comment: "", messageTo: nil, messageText: nil, messageId: nil)
        }

        var type: AprsPacketType = .other
        var lat: Double? = nil
        var lon: Double? = nil
        var symT: CharacterCodable? = nil
        var symC: CharacterCodable? = nil
        var comment = info
        var msgTo: String? = nil
        var msgText: String? = nil
        var msgId: String? = nil
        var objName: String? = nil

        switch first {
        case "!", "=":
            type = .position
            let body = String(info.dropFirst(1))
            if let p = parseUncompressedPos(body) ?? parseCompressedPos(body) {
                lat = p.lat; lon = p.lon; symT = CharacterCodable(p.tbl); symC = CharacterCodable(p.code); comment = p.rest
            }
        case "/", "@":
            type = .position
            if info.count > 8 {
                let body = String(info.dropFirst(8))
                if let p = parseUncompressedPos(body) ?? parseCompressedPos(body) {
                    lat = p.lat; lon = p.lon; symT = CharacterCodable(p.tbl); symC = CharacterCodable(p.code); comment = p.rest
                }
            }
        case "`", "'":
            type = .position
            if let p = parseMicE(destination: destination, info: info) {
                lat = p.lat; lon = p.lon; symT = CharacterCodable(p.tbl); symC = CharacterCodable(p.code); comment = p.rest
            }
        case ";":
            type = .object
            if info.count > 18 {
                let nameEnd = info.index(info.startIndex, offsetBy: 10)
                let rawObj = String(info[info.index(after: info.startIndex)..<nameEnd]).trimmingCharacters(in: .whitespaces)
                if !rawObj.isEmpty { objName = rawObj }
                let body = String(info.dropFirst(18))
                if let p = parseUncompressedPos(body) ?? parseCompressedPos(body) {
                    lat = p.lat; lon = p.lon; symT = CharacterCodable(p.tbl); symC = CharacterCodable(p.code); comment = p.rest
                }
            }
        case ")":
            type = .object
            if let sep = info.dropFirst(1).firstIndex(where: { $0 == "!" || $0 == "_" }) {
                let rawItem = String(info[info.index(after: info.startIndex)..<sep]).trimmingCharacters(in: .whitespaces)
                if !rawItem.isEmpty { objName = rawItem }
                let body = String(info[info.index(after: sep)...])
                if let p = parseUncompressedPos(body) ?? parseCompressedPos(body) {
                    lat = p.lat; lon = p.lon; symT = CharacterCodable(p.tbl); symC = CharacterCodable(p.code); comment = p.rest
                }
            }
        case ":":
            type = .message
            if info.count >= 11 {
                let addrIdx = info.index(info.startIndex, offsetBy: 1)
                let endAddr = info.index(addrIdx, offsetBy: 9)
                if info[endAddr] == ":" {
                    msgTo = String(info[addrIdx..<endAddr]).trimmingCharacters(in: .whitespaces)
                    let payload = String(info[info.index(after: endAddr)...])
                    if let brace = payload.lastIndex(of: "{") {
                        msgText = String(payload[..<brace])
                        msgId = String(payload[payload.index(after: brace)...])
                    } else {
                        msgText = payload
                    }
                    comment = msgText ?? ""
                }
            }
        case ">":
            type = .status
            comment = String(info.dropFirst(1))
        case "_":
            type = .weather
        default:
            type = .other
        }

        return AprsPacket(
            id: UUID(), timestamp: timestamp, direction: direction,
            source: source, destination: destination, path: path, info: info,
            type: type, latitude: lat, longitude: lon,
            symbolTable: symT, symbolCode: symC, comment: comment,
            messageTo: msgTo, messageText: msgText, messageId: msgId,
            objectName: objName
        )
    }

    // MARK: - Private Helpers
    private static func decodeAddress(_ data: Data, offset: Int) -> String {
        var call = ""
        for i in 0..<6 {
            let ch = Character(UnicodeScalar(data[offset + i] >> 1))
            if ch != " " { call.append(ch) }
        }
        let ssid = (data[offset + 6] >> 1) & 0x0F
        return ssid > 0 ? "\(call)-\(ssid)" : call
    }

    private static func encodeAddress(_ text: String, isLast: Bool) -> Data {
        let parts = text.uppercased().split(separator: "-", maxSplits: 1)
        let call = String(parts.first ?? "")
        let ssid = parts.count > 1 ? (UInt8(parts[1]) ?? 0) & 0x0F : 0
        var bytes = Data(capacity: 7)
        let chars = Array(call.utf8)
        for i in 0..<6 {
            let c: UInt8 = i < chars.count ? chars[i] : 0x20
            bytes.append(c << 1)
        }
        let ssidByte: UInt8 = 0x60 | (ssid << 1) | (isLast ? 0x01 : 0x00)
        bytes.append(ssidByte)
        return bytes
    }

    private static func formatAprsLat(_ lat: Double) -> String {
        let hemi = lat >= 0 ? "N" : "S"
        let a = abs(lat)
        let d = Int(a)
        let m = (a - Double(d)) * 60.0
        return String(format: "%02d%05.2f%@", d, m, hemi)
    }

    private static func formatAprsLon(_ lon: Double) -> String {
        let hemi = lon >= 0 ? "E" : "W"
        let a = abs(lon)
        let d = Int(a)
        let m = (a - Double(d)) * 60.0
        return String(format: "%03d%05.2f%@", d, m, hemi)
    }

    private static func parseUncompressedPos(_ s: String) -> (lat: Double, lon: Double, tbl: String, code: String, rest: String)? {
        let chars = Array(s)
        guard chars.count >= 19 else { return nil }
        guard chars[4] == ".", (chars[7] == "N" || chars[7] == "S"),
              chars[14] == ".", (chars[17] == "E" || chars[17] == "W") else { return nil }

        let latStr = String(chars[0..<7]).replacingOccurrences(of: " ", with: "0")
        let lonStr = String(chars[9..<17]).replacingOccurrences(of: " ", with: "0")
        guard let latDeg = Double(latStr.prefix(2)), let latMin = Double(latStr.dropFirst(2)),
              let lonDeg = Double(lonStr.prefix(3)), let lonMin = Double(lonStr.dropFirst(3)) else { return nil }

        var lat = latDeg + latMin / 60.0
        var lon = lonDeg + lonMin / 60.0
        if chars[7] == "S" { lat = -lat }
        if chars[17] == "W" { lon = -lon }
        let rest = chars.count > 19 ? String(chars[19...]) : ""
        return (lat, lon, String(chars[8]), String(chars[18]), rest)
    }

    /// APRS Base91 压缩位置解析：symTable(1) + yyyy(4) + xxxx(4) + symCode(1) + csT(3)
    private static func parseCompressedPos(_ s: String) -> (lat: Double, lon: Double, tbl: String, code: String, rest: String)? {
        let bytes = Array(s.utf8)
        guard bytes.count >= 13 else { return nil }
        let tByte = bytes[0]
        let isValidTbl = (tByte == 47 || tByte == 92 || (tByte >= 65 && tByte <= 90) || (tByte >= 97 && tByte <= 106))
        guard isValidTbl else { return nil }
        for i in 1...8 {
            if bytes[i] < 33 || bytes[i] > 123 { return nil }
        }
        let y = (Int(bytes[1]) - 33) * 753571 + (Int(bytes[2]) - 33) * 8281 + (Int(bytes[3]) - 33) * 91 + (Int(bytes[4]) - 33)
        let x = (Int(bytes[5]) - 33) * 753571 + (Int(bytes[6]) - 33) * 8281 + (Int(bytes[7]) - 33) * 91 + (Int(bytes[8]) - 33)
        let lat = 90.0 - Double(y) / 380926.0
        let lon = -180.0 + Double(x) / 190463.0
        guard lat >= -90 && lat <= 90 && lon >= -180 && lon <= 180 else { return nil }

        let tbl: String
        if tByte >= 97 && tByte <= 106 {
            tbl = String(UnicodeScalar(tByte - 97 + 48))
        } else {
            tbl = String(UnicodeScalar(tByte))
        }
        let code = String(UnicodeScalar(bytes[9]))
        let rest = s.count > 13 ? String(s.dropFirst(13)) : ""
        return (lat, lon, tbl, code, rest)
    }

    private static func parseMicE(destination: String, info: String) -> (lat: Double, lon: Double, tbl: String, code: String, rest: String)? {
        let dst = Array(destination.uppercased().prefix(6))
        let inf = Array(info.utf8)
        guard dst.count == 6, inf.count >= 9 else { return nil }
        var d: [Int] = []
        for c in dst {
            guard let v = c.asciiValue else { return nil }
            if v >= 48 && v <= 57 { d.append(Int(v - 48)) }
            else if v >= 65 && v <= 74 { d.append(Int(v - 65)) }
            else if v >= 80 && v <= 89 { d.append(Int(v - 80)) }
            else if c == "K" || c == "L" || c == "Z" || c == " " { d.append(0) }
            else { return nil }
        }
        let north = (dst[3].asciiValue ?? 0) >= 80
        let lon100 = (dst[4].asciiValue ?? 0) >= 80
        let west = (dst[5].asciiValue ?? 0) >= 80

        let latDeg = Double(d[0] * 10 + d[1])
        let latMin = Double(d[2] * 10 + d[3]) + Double(d[4] * 10 + d[5]) / 100.0
        let lat = (latDeg + latMin / 60.0) * (north ? 1.0 : -1.0)

        var deg = Int(inf[1]) - 28
        if lon100 { deg += 100 }
        if deg >= 180 && deg <= 189 { deg -= 80 }
        else if deg >= 190 && deg <= 199 { deg -= 190 }
        var min = Int(inf[2]) - 28
        if min >= 60 { min -= 60 }
        let hun = Int(inf[3]) - 28
        let lon = (Double(deg) + (Double(min) + Double(hun) / 100.0) / 60.0) * (west ? -1.0 : 1.0)

        let code = String(UnicodeScalar(inf[7]))
        let tbl = String(UnicodeScalar(inf[8]))
        let rest = info.count > 9 ? String(info.dropFirst(9)) : ""
        return (lat, lon, tbl, code, rest)
    }
}
