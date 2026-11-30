import Foundation
import Network
import CoreLocation

/// APRS-IS 主干网客户端（TCP 14580，支持自动选服与故障切换、只读自动连接以及 RX-iGate 上传）
@MainActor
final class AprsIsClient: ObservableObject {
    enum ConnectionState: String {
        case off = "未连接"
        case connecting = "连接中…"
        case logged = "已登录"
    }

    @Published var state: ConnectionState = .off
    @Published var verified: Bool = false
    @Published var readOnlyMode: Bool = false
    @Published var serverName: String?
    @Published var activeHost: String = ""
    @Published var lastError: String?
    @Published var gatedCount: Int = 0
    @Published var rxCount: Int = 0

    var onLine: ((String) -> Void)?
    var onLog: ((String) -> Void)?

    private var conn: NWConnection?
    private var wantRun: Bool = false
    private var call: String = "N0CALL"
    private var requestedServer: String = "auto"
    private var candidateHosts: [String] = []
    private var candidateIndex: Int = 0
    private var lastPort: UInt16 = 14580
    private var lastFilter: String = ""
    private var lastCoord: CLLocationCoordinate2D?
    private var keepaliveTimer: DispatchSourceTimer?
    private var connectTimeoutTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var pathMonitor: NWPathMonitor?

    /// 标准 APRS-IS Passcode 算法（呼号去 SSID 大写）
    static func passcode(for callsign: String) -> Int {
        let base = callsign.split(separator: "-").first.map(String.init) ?? callsign
        let clean = base.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if clean.isEmpty || clean == "N0CALL" || clean == "NOCALL" { return -1 }
        var hash = 0x73E2
        let bytes = Array(clean.utf8)
        var i = 0
        while i < bytes.count {
            hash ^= Int(bytes[i]) << 8
            if i + 1 < bytes.count { hash ^= Int(bytes[i + 1]) }
            i += 2
        }
        return hash & 0x7FFF
    }

    /// 按当前经纬度自动排列最优 Tier-2 APRS-IS 服务器候选列表（失败自动切换下一台）
    static func preferredServers(for coord: CLLocationCoordinate2D?) -> [String] {
        guard let c = coord else {
            return ["rotate.aprs2.net", "asia.aprs2.net", "china.aprs2.net"]
        }
        let lat = c.latitude
        let lon = c.longitude
        if lat >= 18 && lat <= 54 && lon >= 73 && lon <= 136 {
            return ["china.aprs2.net", "asia.aprs2.net", "rotate.aprs2.net"]
        } else if lon >= 60 && lon <= 180 && lat >= -15 && lat <= 60 {
            return ["asia.aprs2.net", "rotate.aprs2.net", "china.aprs2.net"]
        } else if lon >= -15 && lon <= 55 && lat >= 35 && lat <= 72 {
            return ["euro.aprs2.net", "rotate.aprs2.net"]
        } else if lon >= -170 && lon <= -50 && lat >= 15 && lat <= 75 {
            return ["noam.aprs2.net", "rotate.aprs2.net"]
        } else {
            return ["rotate.aprs2.net", "noam.aprs2.net", "euro.aprs2.net", "asia.aprs2.net"]
        }
    }

    func connect(callsign: String, server: String = "auto", port: UInt16 = 14580, filter: String = "", coordinate: CLLocationCoordinate2D? = nil) {
        let trimmedCall = callsign.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let isPlaceholder = trimmedCall.isEmpty || trimmedCall.hasPrefix("N0CALL") || trimmedCall.hasPrefix("NOCALL")
        let loginCall = isPlaceholder ? "N0CALL" : trimmedCall

        disconnect()
        wantRun = true
        call = loginCall
        readOnlyMode = isPlaceholder
        requestedServer = server.trimmingCharacters(in: .whitespacesAndNewlines)
        lastPort = port
        lastFilter = filter
        lastCoord = coordinate
        verified = false
        serverName = nil
        lastError = nil

        if requestedServer.isEmpty || requestedServer == "auto" {
            candidateHosts = Self.preferredServers(for: coordinate)
        } else {
            // 手动指定服务器时，保留 rotate.aprs2.net 作为兜底
            var list = [requestedServer]
            if requestedServer != "rotate.aprs2.net" {
                list.append("rotate.aprs2.net")
            }
            candidateHosts = list
        }
        candidateIndex = 0
        startPathMonitor()
        openCurrentCandidate()
    }

    private func openCurrentCandidate() {
        guard wantRun, !candidateHosts.isEmpty else { return }
        let host = candidateHosts[candidateIndex % candidateHosts.count]
        activeHost = host
        state = .connecting
        lastError = nil

        connectTimeoutTask?.cancel()
        conn?.cancel()
        conn = nil

        guard let nwPort = NWEndpoint.Port(rawValue: lastPort) else {
            lastError = "Invalid port \(lastPort)"
            state = .off
            return
        }

        let tcpOptions = NWProtocolTCP.Options()
        tcpOptions.connectionTimeout = 6
        let params = NWParameters(tls: nil, tcp: tcpOptions)
        let c = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: params)
        conn = c

        c.stateUpdateHandler = { [weak self] st in
            Task { @MainActor in
                guard let self, self.conn === c else { return }
                switch st {
                case .ready:
                    self.connectTimeoutTask?.cancel()
                    self.connectTimeoutTask = nil
                    self.sendLogin()
                case .failed(let e):
                    self.lastError = e.localizedDescription
                    self.failoverOrRetry()
                case .waiting(let e):
                    self.lastError = e.localizedDescription
                default:
                    break
                }
            }
        }

        // 7 秒连接超时，超时自动切换下一台 APRS-IS 服务器
        connectTimeoutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 7_000_000_000)
            guard let self, !Task.isCancelled, self.conn === c, self.state == .connecting else { return }
            self.onLog?("APRS-IS \(host) timed out, switching server...")
            self.failoverOrRetry()
        }

        receiveLoop(c, Data())
        c.start(queue: .global(qos: .utility))
        onLog?("Connecting APRS-IS \(host):\(lastPort)...")
    }

    private func failoverOrRetry() {
        connectTimeoutTask?.cancel()
        connectTimeoutTask = nil
        conn?.cancel()
        conn = nil
        state = .off
        guard wantRun else { return }

        if candidateIndex + 1 < candidateHosts.count {
            candidateIndex += 1
            openCurrentCandidate()
        } else {
            candidateIndex = 0
            scheduleReconnect()
        }
    }

    func disconnect() {
        wantRun = false
        connectTimeoutTask?.cancel()
        connectTimeoutTask = nil
        reconnectTask?.cancel()
        reconnectTask = nil
        keepaliveTimer?.cancel()
        keepaliveTimer = nil
        conn?.cancel()
        conn = nil
        state = .off
        verified = false
    }

    private func sendLogin() {
        let pass = readOnlyMode ? -1 : Self.passcode(for: call)
        let filterPart = lastFilter.isEmpty ? "" : " filter \(lastFilter)"
        let line = "user \(call) pass \(pass) vers UVK10-BLE 1.0\(filterPart)"
        sendRawLine(line)
        state = .logged
        lastError = nil
        startKeepalive()
        onLog?("Logged into APRS-IS \(activeHost) (\(call)\(readOnlyMode ? " RO" : ""))")
    }

    private func sendRawLine(_ line: String) {
        guard let c = conn, let data = (line + "\r\n").data(using: .utf8) else { return }
        c.send(content: data, completion: .contentProcessed { _ in })
    }

    /// 将电台 RF 收到的 APRS 帧按 aprs-is.net 规范打包为 RX-iGate 行并推送至主干网
    @discardableResult
    func gatePacket(_ pkt: AprsPacket) -> Bool {
        guard state == .logged, verified, !readOnlyMode, let c = conn else { return false }
        guard let line = Self.buildGateLine(pkt: pkt, igateCall: call) else { return false }
        c.send(content: line + Data([0x0D, 0x0A]), completion: .contentProcessed { _ in })
        gatedCount += 1
        onLog?("iGate TX: \(pkt.source) (\(pkt.type.rawValue))")
        return true
    }

    /// 构造标准 qAO RX-iGate 行（遵循 aprs-is.net IGate 规范）
    static func buildGateLine(pkt: AprsPacket, igateCall: String) -> Data? {
        var src = pkt.source
        var dst = pkt.destination
        var path = pkt.path
        var info = pkt.info

        func isBlockedPath(_ p: String) -> Bool {
            let u = p.uppercased()
            return u.contains("TCPIP") || u.contains("TCPXX") || u.contains("NOGATE") || u.contains("RFONLY")
        }

        if isBlockedPath(path) { return nil }

        if info.hasPrefix("}") {
            let body = String(info.dropFirst())
            guard let colon = body.firstIndex(of: ":"),
                  let gt = body.firstIndex(of: ">"), gt < colon else { return nil }
            src = String(body[..<gt])
            let rest = body[body.index(after: gt)..<colon].split(separator: ",", maxSplits: 1)
            guard let d = rest.first, !src.isEmpty else { return nil }
            dst = String(d)
            path = rest.count > 1 ? String(rest[1]) : ""
            if isBlockedPath(path) { return nil }
            info = String(body[body.index(after: colon)...])
        }

        if let cut = info.firstIndex(where: { $0 == "\r" || $0 == "\n" || $0 == "\0" }) {
            info = String(info[..<cut])
        }
        guard !src.isEmpty, !dst.isEmpty, !info.isEmpty else { return nil }

        let hdr = path.isEmpty ? "\(src)>\(dst)" : "\(src)>\(dst),\(path)"
        return Data("\(hdr),qAO,\(igateCall):\(info)".utf8)
    }

    private func startKeepalive() {
        keepaliveTimer?.cancel()
        let t = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        t.schedule(deadline: .now() + 300, repeating: 300)
        t.setEventHandler { [weak self] in
            Task { @MainActor in self?.sendRawLine("# UVK10-BLE keepalive") }
        }
        t.resume()
        keepaliveTimer = t
    }

    private func startPathMonitor() {
        guard pathMonitor == nil else { return }
        let m = NWPathMonitor()
        m.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            Task { @MainActor in
                guard let self, self.wantRun, self.state == .off else { return }
                self.candidateIndex = 0
                self.openCurrentCandidate()
            }
        }
        m.start(queue: .global(qos: .utility))
        pathMonitor = m
    }

    private func scheduleReconnect() {
        guard wantRun else { return }
        reconnectTask?.cancel()
        reconnectTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            guard let self, !Task.isCancelled, self.wantRun, self.state == .off else { return }
            self.openCurrentCandidate()
        }
    }

    private nonisolated func receiveLoop(_ c: NWConnection, _ carry: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, done, err in
            guard let self else { return }
            var buf = carry
            if let data {
                buf.append(data)
                var extracted: [String] = []
                while let nl = buf.firstIndex(of: 0x0A) {
                    var lineData = buf[buf.startIndex..<nl]
                    if lineData.last == 0x0D { lineData = lineData.dropLast() }
                    let decoded = String(data: lineData, encoding: .utf8) ?? String(data: lineData, encoding: .isoLatin1)
                    if let s = decoded, !s.isEmpty {
                        extracted.append(s)
                    }
                    buf.removeSubrange(buf.startIndex...nl)
                }
                if !extracted.isEmpty {
                    Task { @MainActor in
                        guard self.conn === c else { return }
                        for line in extracted {
                            self.handleServerLine(line)
                        }
                    }
                }
            }
            if done || err != nil {
                Task { @MainActor in
                    guard self.conn === c else { return }
                    self.failoverOrRetry()
                }
                return
            }
            self.receiveLoop(c, buf)
        }
    }

    private func handleServerLine(_ line: String) {
        if line.hasPrefix("#") {
            let lower = line.lowercased()
            if lower.contains("logresp") {
                verified = lower.contains(" verified")
                if let r = line.range(of: "server ") {
                    serverName = String(line[r.upperBound...].prefix { !$0.isWhitespace && $0 != "," })
                }
                if !verified && !readOnlyMode {
                    lastError = L10n.tr("Passcode 未验证，上报会被主干网丢弃")
                } else {
                    lastError = nil
                }
            }
            return
        }
        rxCount += 1
        onLine?(line)
    }
}
