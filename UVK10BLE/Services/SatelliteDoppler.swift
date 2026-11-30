import Foundation

/// 5 档多普勒卫星信道单档描述（默认写入原厂末尾空槽 CH-991 ~ CH-995）
struct SatelliteDopplerStep: Identifiable, Equatable {
    let stepIndex: Int          // 0..4 (+10k, +5k, 0, -5k, -10k)
    let channelIndex: Int       // 0-based (990 => CH-991)
    let offsetKHz: Int          // +10, +5, 0, -5, -10
    let rxMHz: Double
    let txMHz: Double
    let toneHz: Double?
    let channelName: String

    var id: Int { stepIndex }
    var channelNumber: Int { channelIndex + 1 }
    var offsetTag: String {
        if offsetKHz > 0 { return "+\(offsetKHz)k" }
        if offsetKHz < 0 { return "\(offsetKHz)k" }
        return "0"
    }
}

extension RadioStore {
    static let satelliteDopplerStartIndex = 990 // CH-991 ~ CH-995

    /// 为指定卫星生成 5 档多普勒跨段信道（自动区分 U 下 V 上 / V 下 U 上）
    static func buildDopplerSteps(for sat: AmateurSatellite,
                                  startChannelIndex: Int = satelliteDopplerStartIndex) -> [SatelliteDopplerStep] {
        let shortName = sat.name
            .components(separatedBy: " ").first?
            .prefix(8) ?? "SAT"
        let uhfIsDownlink = sat.isReceiveOnly || sat.downlinkMHz >= 300.0
        let stepKHz = (sat.isReceiveOnly && sat.downlinkMHz < 300.0) ? [3, 2, 0, -2, -3] : [10, 5, 0, -5, -10]

        return stepKHz.enumerated().map { idx, kHz in
            let deltaMHz = Double(kHz) / 1000.0
            let rx = uhfIsDownlink ? (sat.downlinkMHz + deltaMHz) : sat.downlinkMHz
            let tx = sat.isReceiveOnly ? rx : (uhfIsDownlink ? sat.uplinkMHz : (sat.uplinkMHz - deltaMHz))
            let tag = kHz > 0 ? "+\(kHz)k" : (kHz < 0 ? "\(kHz)k" : "0")
            return SatelliteDopplerStep(
                stepIndex: idx,
                channelIndex: startChannelIndex + idx,
                offsetKHz: kHz,
                rxMHz: rx,
                txMHz: tx,
                toneHz: sat.isReceiveOnly ? nil : sat.toneHz,
                channelName: "\(shortName) \(tag)"
            )
        }
    }

    /// 根据当前实时视线角计算推荐使用的 5 档索引 (0..4)
    static func recommendedDopplerStepIndex(for sat: AmateurSatellite, lookAngle: SatelliteLookAngle) -> Int {
        let uhfIsDownlink = sat.isReceiveOnly || sat.downlinkMHz >= 300.0
        let shiftKHz: Double
        if uhfIsDownlink {
            shiftKHz = (lookAngle.dopplerDownlinkMHz(nominalMHz: sat.downlinkMHz) - sat.downlinkMHz) * 1000.0
        } else {
            shiftKHz = -(lookAngle.dopplerUplinkMHz(nominalMHz: sat.uplinkMHz) - sat.uplinkMHz) * 1000.0
        }
        let thresh = (sat.isReceiveOnly && sat.downlinkMHz < 300.0) ? (2.5, 1.0) : (7.5, 2.5)
        switch shiftKHz {
        case thresh.0...:              return 0
        case thresh.1..<thresh.0:      return 1
        case -thresh.1..<thresh.1:     return 2
        case -thresh.0..<(-thresh.1):  return 3
        default:                       return 4
        }
    }

    /// 一键将当前卫星的 5 档多普勒跨段信道写入原厂外置 Flash（CH-991 ~ CH-995，单守过境通联用）
    func writeSatelliteDopplerChannels(for sat: AmateurSatellite,
                                       startChannelIndex: Int = RadioStore.satelliteDopplerStartIndex) async {
        guard ble.state.isConnected else {
            statusBanner = L10n.tr("请先连接 UV-K10 Pro 蓝牙")
            return
        }
        let steps = Self.buildDopplerSteps(for: sat, startChannelIndex: startChannelIndex)
        var payload = Data(capacity: steps.count * K10MemoryMap.channelRecordSize)
        var attrs = Data(capacity: steps.count)

        for st in steps {
            var ch = K10Channel.empty(index: st.channelIndex)
            ch.rxFreqMHz = st.rxMHz
            let diff = st.txMHz - st.rxMHz
            if abs(diff) < 0.0001 {
                ch.offsetDir = .none
                ch.txOffsetMHz = 0
            } else if diff > 0 {
                ch.offsetDir = .plus
                ch.txOffsetMHz = diff
            } else {
                ch.offsetDir = .minus
                ch.txOffsetMHz = -diff
            }
            ch.txPower = .high
            ch.bandwidth = .wide
            ch.modulation = .fm
            ch.rxCtcssTenths = 0
            ch.txCtcssTenths = UInt16(max(0, ((st.toneHz ?? 0) * 10.0).rounded()))
            ch.name = st.channelName
            payload.append(ch.encode())
            attrs.append(ch.attrByte)
        }

        isBusy = true
        progress = 0
        statusBanner = L10n.fmt("正在写入 %@ 5 档多普勒信道 (CH-%d~%d)…", sat.name, startChannelIndex + 1, startChannelIndex + 5)
        defer { isBusy = false }

        do {
            let baseAddr = K10MemoryMap.channelsBase + UInt32(startChannelIndex * K10MemoryMap.channelRecordSize)
            try await ble.writeFlash(address: baseAddr, data: payload) { p in
                Task { @MainActor in self.progress = p * 0.8 }
            }
            let attrAddr = K10MemoryMap.channelAttrBase + UInt32(startChannelIndex)
            try await ble.writeFlash(address: attrAddr, data: attrs) { p in
                Task { @MainActor in self.progress = 0.8 + p * 0.2 }
            }
            try? await Task.sleep(nanoseconds: 200_000_000)
            try? await ble.rebootRadio()
            statusBanner = L10n.fmt("已写入 %@ 5 档信道 (CH-%d~%d)，过境时切单守旋钮换档", sat.name, startChannelIndex + 1, startChannelIndex + 5)
            appendLog("Wrote 5 Doppler channels + 0x011000 attrs for \(sat.name) @ CH-\(startChannelIndex + 1)~\(startChannelIndex + 5) & rebooted")
        } catch {
            statusBanner = L10n.fmt("写入卫星信道失败：%@", error.localizedDescription)
            appendLog("Write satellite channels failed: \(error.localizedDescription)")
        }
    }
}
