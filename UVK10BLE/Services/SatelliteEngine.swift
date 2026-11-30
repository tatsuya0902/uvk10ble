import Foundation
import CoreLocation

/// 业余无线电卫星轨道计算、过境预测与多普勒频率计算引擎（不依赖外部库）
struct AmateurSatellite: Identifiable, Codable, Equatable {
    let id: String           // 唯一转发器 ID（同一颗卫星可含 FM / APRS / SSTV 多频点）
    let noradId: Int         // NORAD Catalog ID
    let name: String
    let mode: String         // FM / APRS / SSTV
    let downlinkMHz: Double
    let uplinkMHz: Double    // 0 表示只收（如 SSTV 下行）
    let toneHz: Double?      // 上行亚音
    var tle1: String
    var tle2: String

    var isReceiveOnly: Bool { uplinkMHz <= 0.0 }
    var isSstv: Bool { mode.uppercased().contains("SSTV") }

    /// 物理卫星名称（用于过境列表按卫星分组展示）
    var satelliteName: String {
        switch noradId {
        case 25544: return "ISS (ZARYA)"
        case 57172: return "UMKA-1 (RS40S)"
        case 59112: return "SONATE-2"
        case 27607: return "SO-50 (SaudiSat-1C)"
        case 43017: return "AO-91 (RadFxSat)"
        case 43678: return "PO-101 (Diwata-2B)"
        case 40908: return "LilacSat-2 (CAS-3H)"
        case 51069: return "TEVEL-1"
        default: return name
        }
    }

    /// 卫星下的频道/模式短标签（用于“选择频道”）
    var channelLabel: String {
        switch id {
        case "iss-fm":     return "FM (437.800 / 145.990)"
        case "iss-aprs":   return "APRS (437.825)"
        case "iss-sstv-u": return "SSTV (437.550)"
        default:           return "\(mode) (\(String(format: "%.3f", downlinkMHz)))"
        }
    }
}

struct SatelliteLookAngle {
    let azimuthDeg: Double
    let elevationDeg: Double
    let rangeKm: Double
    let rangeRateKmS: Double
    let subSatLat: Double
    let subSatLon: Double

    func dopplerDownlinkMHz(nominalMHz: Double) -> Double {
        let cKmS = 299_792.458
        return nominalMHz * (1.0 - rangeRateKmS / cKmS)
    }

    func dopplerUplinkMHz(nominalMHz: Double) -> Double {
        let cKmS = 299_792.458
        return nominalMHz * (1.0 + rangeRateKmS / cKmS)
    }
}

struct SatellitePass: Identifiable {
    let id = UUID()
    let satellite: AmateurSatellite
    let aos: Date
    let tca: Date
    let los: Date
    let maxElevationDeg: Double
    let aosAzimuthDeg: Double
    let losAzimuthDeg: Double
    let trackPoints: [(az: Double, el: Double)]

    var durationSec: Int { Int(los.timeIntervalSince(aos)) }
    var isActiveNow: Bool {
        let now = Date()
        return now >= aos && now <= los
    }
}

enum SatelliteEngine {
    private static let issTle1 = "1 25544U 98067A   26330.50000000  .00016717  00000-0  10270-3 0  9993"
    private static let issTle2 = "2 25544  51.6400 247.4627 0006703 130.5360 229.5910 15.49815350482012"

    /// 内置常用业余无线电卫星目录（含 FM 语音、APRS 与 SSTV 下行频点，支持 CelesTrak 更新最新 TLE）
    static let defaultCatalog: [AmateurSatellite] = [
        AmateurSatellite(
            id: "iss-fm", noradId: 25544, name: "ISS (FM Voice)", mode: "FM Voice",
            downlinkMHz: 437.800, uplinkMHz: 145.990, toneHz: 67.0,
            tle1: issTle1, tle2: issTle2
        ),
        AmateurSatellite(
            id: "iss-aprs", noradId: 25544, name: "ISS (APRS 437.825)", mode: "APRS 1200",
            downlinkMHz: 437.825, uplinkMHz: 437.825, toneHz: nil,
            tle1: issTle1, tle2: issTle2
        ),
        AmateurSatellite(
            id: "iss-sstv-u", noradId: 25544, name: "ISS (SSTV 437.550)", mode: "SSTV UHF",
            downlinkMHz: 437.550, uplinkMHz: 0, toneHz: nil,
            tle1: issTle1, tle2: issTle2
        ),
        AmateurSatellite(
            id: "umka1-sstv", noradId: 57172, name: "UMKA-1 (RS40S · SSTV)", mode: "SSTV",
            downlinkMHz: 437.625, uplinkMHz: 0, toneHz: nil,
            tle1: "1 57172U 23091E   26330.50000000  .00004500  00000-0  18000-3 0  9992",
            tle2: "2 57172  97.6000  50.0000 0012000 100.0000 260.0000 15.10000000180001"
        ),
        AmateurSatellite(
            id: "sonate2-sstv", noradId: 59112, name: "SONATE-2 (SSTV)", mode: "SSTV",
            downlinkMHz: 145.880, uplinkMHz: 0, toneHz: nil,
            tle1: "1 59112U 24043D   26330.50000000  .00005000  00000-0  19000-3 0  9991",
            tle2: "2 59112  97.4500  70.0000 0011000  95.0000 265.0000 15.19000000140002"
        ),
        AmateurSatellite(
            id: "so50", noradId: 27607, name: "SO-50 (SaudiSat-1C)", mode: "FM Voice",
            downlinkMHz: 436.795, uplinkMHz: 145.850, toneHz: 67.0,
            tle1: "1 27607U 02058C   26330.50000000  .00000450  00000-0  75000-4 0  9991",
            tle2: "2 27607  64.5560 112.4000 0082000 210.1000 149.5000 14.76400000281004"
        ),
        AmateurSatellite(
            id: "ao91", noradId: 43017, name: "AO-91 (RadFxSat)", mode: "FM Voice",
            downlinkMHz: 145.960, uplinkMHz: 435.250, toneHz: 67.0,
            tle1: "1 43017U 17073E   26330.50000000  .00002500  00000-0  15000-3 0  9992",
            tle2: "2 43017  97.6800  45.2000 0210000 180.0000 180.0000 14.92000000412008"
        ),
        AmateurSatellite(
            id: "po101", noradId: 43678, name: "PO-101 (Diwata-2B)", mode: "FM Voice",
            downlinkMHz: 145.900, uplinkMHz: 437.500, toneHz: 141.3,
            tle1: "1 43678U 18084H   26330.50000000  .00001800  00000-0  14000-3 0  9995",
            tle2: "2 43678  97.7900 198.4000 0014000  92.3000 267.9000 14.89000000381001"
        ),
        AmateurSatellite(
            id: "lilacsat2", noradId: 40908, name: "LilacSat-2 (CAS-3H)", mode: "FM / APRS",
            downlinkMHz: 437.200, uplinkMHz: 144.350, toneHz: nil,
            tle1: "1 40908U 15049K   26330.50000000  .00004500  00000-0  19000-3 0  9994",
            tle2: "2 40908  97.4500  88.1000 0012000 120.4000 239.7000 15.16000000512003"
        ),
        AmateurSatellite(
            id: "tevel1", noradId: 51069, name: "TEVEL-1", mode: "FM Voice",
            downlinkMHz: 436.400, uplinkMHz: 145.970, toneHz: nil,
            tle1: "1 51069U 22002AC  26330.50000000  .00006000  00000-0  22000-3 0  9990",
            tle2: "2 51069  97.4800 310.2000 0011000  60.2000 299.9000 15.22000000241009"
        )
    ]

    // MARK: - TLE Parsing & J2-Perturbed Orbit Propagation
    private struct Elements {
        let epochJD: Double
        let incRad: Double
        let raanRad: Double
        let ecc: Double
        let argpRad: Double
        let m0Rad: Double
        let meanMotionRadMin: Double
    }

    private static func parseTLE(_ l1: String, _ l2: String) -> Elements? {
        guard l1.count >= 68, l2.count >= 68 else { return nil }
        func sub(_ s: String, _ a: Int, _ b: Int) -> Double? {
            let start = s.index(s.startIndex, offsetBy: a)
            let end = s.index(s.startIndex, offsetBy: b)
            return Double(s[start..<end].trimmingCharacters(in: .whitespaces))
        }
        guard let epochYr = sub(l1, 18, 20),
              let epochDay = sub(l1, 20, 32),
              let incDeg = sub(l2, 8, 16),
              let raanDeg = sub(l2, 17, 25),
              let eccStr = sub(l2, 26, 33),
              let argpDeg = sub(l2, 34, 42),
              let m0Deg = sub(l2, 43, 51),
              let revDay = sub(l2, 52, 63) else { return nil }

        let year = epochYr < 57 ? 2000 + Int(epochYr) : 1900 + Int(epochYr)
        let jdJan1 = julianDate(year: year, month: 1, day: 1, hour: 0)
        let epochJD = jdJan1 + (epochDay - 1.0)
        let d2r = Double.pi / 180.0
        return Elements(
            epochJD: epochJD,
            incRad: incDeg * d2r,
            raanRad: raanDeg * d2r,
            ecc: eccStr * 1e-7,
            argpRad: argpDeg * d2r,
            m0Rad: m0Deg * d2r,
            meanMotionRadMin: revDay * 2.0 * Double.pi / 1440.0
        )
    }

    private static func julianDate(date: Date) -> Double {
        date.timeIntervalSince1970 / 86400.0 + 2440587.5
    }

    private static func julianDate(year: Int, month: Int, day: Int, hour: Double) -> Double {
        let a = (14 - month) / 12
        let y = year + 4800 - a
        let m = month + 12 * a - 3
        let jdn = day + (153 * m + 2) / 5 + 365 * y + y / 4 - y / 100 + y / 400 - 32045
        return Double(jdn) - 0.5 + hour / 24.0
    }

    private static func gmstRad(jd: Double) -> Double {
        let t = (jd - 2451545.0) / 36525.0
        var gmstDeg = 280.46061837 + 360.98564736629 * (jd - 2451545.0) + 0.000387933 * t * t
        gmstDeg = gmstDeg.truncatingRemainder(dividingBy: 360.0)
        if gmstDeg < 0 { gmstDeg += 360.0 }
        return gmstDeg * Double.pi / 180.0
    }

    private static func propagateECI(_ el: Elements, jd: Double) -> (x: Double, y: Double, z: Double, vx: Double, vy: Double, vz: Double) {
        let mu = 398600.4418 // km^3/s^2
        let re = 6378.137    // km
        let j2 = 1.08262668e-3

        let dtMin = (jd - el.epochJD) * 1440.0
        let nRadS = el.meanMotionRadMin / 60.0
        let a = pow(mu / (nRadS * nRadS), 1.0 / 3.0)
        let p = a * (1.0 - el.ecc * el.ecc)

        // J2 secular rates (rad/s)
        let factor = -1.5 * j2 * nRadS * pow(re / p, 2.0)
        let raanDot = factor * cos(el.incRad)
        let argpDot = 0.75 * j2 * nRadS * pow(re / p, 2.0) * (5.0 * cos(el.incRad) * cos(el.incRad) - 1.0)

        let dtSec = dtMin * 60.0
        let raan = el.raanRad + raanDot * dtSec
        let argp = el.argpRad + argpDot * dtSec
        var M = (el.m0Rad + el.meanMotionRadMin * dtMin).truncatingRemainder(dividingBy: 2.0 * .pi)
        if M < 0 { M += 2.0 * .pi }

        // Solve Kepler's equation E - e sin(E) = M
        var E = M
        for _ in 0..<6 {
            E -= (E - el.ecc * sin(E) - M) / (1.0 - el.ecc * cos(E))
        }

        let sinE = sin(E), cosE = cos(E)
        let sqrt1me2 = sqrt(1.0 - el.ecc * el.ecc)
        let r = a * (1.0 - el.ecc * cosE)
        let xOrb = a * (cosE - el.ecc)
        let yOrb = a * sqrt1me2 * sinE

        let vFactor = sqrt(mu * a) / r
        let vxOrb = -vFactor * sinE
        let vyOrb = vFactor * sqrt1me2 * cosE

        let cO = cos(raan), sO = sin(raan)
        let cw = cos(argp), sw = sin(argp)
        let ci = cos(el.incRad), si = sin(el.incRad)

        let px = cO * cw - sO * sw * ci
        let py = sO * cw + cO * sw * ci
        let pz = sw * si
        let qx = -cO * sw - sO * cw * ci
        let qy = -sO * sw + cO * cw * ci
        let qz = cw * si

        return (
            px * xOrb + qx * yOrb,
            py * xOrb + qy * yOrb,
            pz * xOrb + qz * yOrb,
            px * vxOrb + qx * vyOrb,
            py * vxOrb + qy * vyOrb,
            pz * vxOrb + qz * vyOrb
        )
    }

    static func lookAngle(for sat: AmateurSatellite, at date: Date, observer: CLLocationCoordinate2D, altKm: Double = 0.05) -> SatelliteLookAngle? {
        guard let el = parseTLE(sat.tle1, sat.tle2) else { return nil }
        let jd = julianDate(date: date)
        let eci = propagateECI(el, jd: jd)
        let gmst = gmstRad(jd: jd)
        let omegaE = 7.2921150e-5 // rad/s

        // Observer ECI position & velocity
        let re = 6378.137
        let lat = observer.latitude * .pi / 180.0
        let lon = observer.longitude * .pi / 180.0
        let theta = gmst + lon
        let rObs = re + altKm
        let ox = rObs * cos(lat) * cos(theta)
        let oy = rObs * cos(lat) * sin(theta)
        let oz = rObs * sin(lat)
        let ovx = -omegaE * oy
        let ovy = omegaE * ox

        let rx = eci.x - ox, ry = eci.y - oy, rz = eci.z - oz
        let rvx = eci.vx - ovx, rvy = eci.vy - ovy, rvz = eci.vz - 0.0
        let range = sqrt(rx * rx + ry * ry + rz * rz)
        let rangeRate = (rx * rvx + ry * rvy + rz * rvz) / max(1e-6, range)

        let sinLat = sin(lat), cosLat = cos(lat)
        let sinTh = sin(theta), cosTh = cos(theta)
        let south = sinLat * cosTh * rx + sinLat * sinTh * ry - cosLat * rz
        let east  = -sinTh * rx + cosTh * ry
        let up    = cosLat * cosTh * rx + cosLat * sinTh * ry + sinLat * rz

        let elRad = asin(max(-1.0, min(1.0, up / max(1e-6, range))))
        var azDeg = atan2(east, -south) * 180.0 / .pi
        if azDeg < 0 { azDeg += 360.0 }

        // Sub-satellite lat/lon
        let satLat = atan2(eci.z, sqrt(eci.x * eci.x + eci.y * eci.y)) * 180.0 / .pi
        var satLon = (atan2(eci.y, eci.x) - gmst) * 180.0 / .pi
        while satLon > 180 { satLon -= 360 }
        while satLon < -180 { satLon += 360 }

        return SatelliteLookAngle(
            azimuthDeg: azDeg,
            elevationDeg: elRad * 180.0 / .pi,
            rangeKm: range,
            rangeRateKmS: rangeRate,
            subSatLat: satLat,
            subSatLon: satLon
        )
    }

    /// 预测未来 hours 小时内仰角 >= minElDeg 的过境列表（每条过境均回溯至真实 0° AOS 并延伸至真实 0° LOS）
    static func predictPasses(for satellites: [AmateurSatellite], observer: CLLocationCoordinate2D, hours: Int = 18, minElDeg: Double = 10.0) -> [SatellitePass] {
        let start = Date()
        let end = start.addingTimeInterval(Double(hours) * 3600.0)
        var passes: [SatellitePass] = []

        // 按物理卫星 (noradId) 去重预测过境，避免同一颗卫星因多频道重复出现在过境列表中
        var seenNorad = Set<Int>()
        let uniqueSats = satellites.filter { seenNorad.insert($0.noradId).inserted }

        for sat in uniqueSats {
            var t = start
            while t <= end {
                if let la = lookAngle(for: sat, at: t, observer: observer), la.elevationDeg >= 0 {
                    if let pass = buildFullPass(for: sat, seedTime: t, observer: observer) {
                        if pass.maxElevationDeg >= minElDeg {
                            passes.append(pass)
                        }
                        // 跳过本次过境结束之后再继续扫描，避免重复命中同一圈
                        t = pass.los.addingTimeInterval(120.0)
                        continue
                    }
                }
                t = t.addingTimeInterval(30.0)
            }
        }
        return passes.sorted { $0.aos < $1.aos }
    }

    /// 给定过境中任意仰角 >= 0° 的时刻，向前后精确回溯至地平线 0°（AOS / LOS）并生成完整 10 秒步长弧线
    private static func buildFullPass(for sat: AmateurSatellite, seedTime: Date, observer: CLLocationCoordinate2D) -> SatellitePass? {
        guard let seedLa = lookAngle(for: sat, at: seedTime, observer: observer), seedLa.elevationDeg >= 0 else {
            return nil
        }

        // 1. 向前搜索真实 AOS（支持正在过境中回溯到真实升起时刻，最长回溯 30 分钟）
        var aos = seedTime
        var prevT = seedTime
        var prevLa = seedLa
        for step in stride(from: 10.0, through: 1800.0, by: 10.0) {
            let t = seedTime.addingTimeInterval(-step)
            guard let la = lookAngle(for: sat, at: t, observer: observer) else { break }
            if la.elevationDeg >= 0 {
                aos = t
                prevT = t
                prevLa = la
            } else {
                // 线性插值到精确 el = 0° 时刻
                let denom = prevLa.elevationDeg - la.elevationDeg
                if denom > 1e-4 {
                    let frac = prevLa.elevationDeg / denom
                    aos = prevT.addingTimeInterval(-10.0 * frac)
                }
                break
            }
        }

        // 2. 向后搜索真实 LOS（最长向后 30 分钟）
        var los = seedTime
        var lastAboveT = seedTime
        var lastAboveLa = seedLa
        for step in stride(from: 10.0, through: 1800.0, by: 10.0) {
            let t = seedTime.addingTimeInterval(step)
            guard let la = lookAngle(for: sat, at: t, observer: observer) else { break }
            if la.elevationDeg >= 0 {
                los = t
                lastAboveT = t
                lastAboveLa = la
            } else {
                let denom = lastAboveLa.elevationDeg - la.elevationDeg
                if denom > 1e-4 {
                    let frac = lastAboveLa.elevationDeg / denom
                    los = lastAboveT.addingTimeInterval(10.0 * frac)
                }
                break
            }
        }

        guard los > aos else { return nil }

        // 3. 按 10 秒间隔采样完整地平线到地平线轨迹，首尾钉在 0° 地平圈
        var pts: [(az: Double, el: Double)] = []
        var maxEl = -90.0
        var tca = aos

        if let aosLa = lookAngle(for: sat, at: aos, observer: observer) {
            pts.append((aosLa.azimuthDeg, max(0.0, aosLa.elevationDeg)))
            maxEl = aosLa.elevationDeg
        }
        var sampleT = aos.addingTimeInterval(10.0)
        while sampleT < los {
            if let la = lookAngle(for: sat, at: sampleT, observer: observer) {
                let el = max(0.0, la.elevationDeg)
                pts.append((la.azimuthDeg, el))
                if la.elevationDeg > maxEl {
                    maxEl = la.elevationDeg
                    tca = sampleT
                }
            }
            sampleT = sampleT.addingTimeInterval(10.0)
        }
        if let losLa = lookAngle(for: sat, at: los, observer: observer) {
            pts.append((losLa.azimuthDeg, max(0.0, losLa.elevationDeg)))
            if losLa.elevationDeg > maxEl {
                maxEl = losLa.elevationDeg
                tca = los
            }
        }

        guard pts.count >= 2 else { return nil }
        return SatellitePass(
            satellite: sat,
            aos: aos,
            tca: tca,
            los: los,
            maxElevationDeg: maxEl,
            aosAzimuthDeg: pts.first!.az,
            losAzimuthDeg: pts.last!.az,
            trackPoints: pts
        )
    }

    /// 计算当前正在过境的完整弧线（与实时位置共享同一观察者坐标，确保卫星严格走在完整 0°→0° 轨迹上）
    static func currentPassTrack(for sat: AmateurSatellite, at now: Date, observer: CLLocationCoordinate2D) -> [(az: Double, el: Double)] {
        buildFullPass(for: sat, seedTime: now, observer: observer)?.trackPoints ?? []
    }

    /// 从 CelesTrak 更新业余卫星最新 TLE
    static func refreshTLEs(catalog: [AmateurSatellite]) async throws -> [AmateurSatellite] {
        guard let url = URL(string: "https://celestrak.org/NORAD/elements/gp.php?GROUP=amateur&FORMAT=tle") else {
            return catalog
        }
        let (data, _) = try await URLSession.shared.data(from: url)
        guard let text = String(data: data, encoding: .utf8) else { return catalog }
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }

        var byId: [Int: (String, String)] = [:]
        var i = 0
        while i + 2 < lines.count {
            let l1 = lines[i + 1], l2 = lines[i + 2]
            if l1.hasPrefix("1 "), l2.hasPrefix("2 "), let norad = Int(l1.dropFirst(2).prefix(5).trimmingCharacters(in: .whitespaces)) {
                byId[norad] = (l1, l2)
                i += 3
            } else {
                i += 1
            }
        }

        return catalog.map { sat in
            var copy = sat
            if let (l1, l2) = byId[sat.noradId] {
                copy.tle1 = l1
                copy.tle2 = l2
            }
            return copy
        }
    }
}
