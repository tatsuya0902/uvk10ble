import SwiftUI
import CoreLocation
import UIKit

struct SatelliteTabView: View {
    @EnvironmentObject var store: RadioStore
    @State private var selectedNoradId: Int = 25544
    @State private var selectedSatId: String = "iss-fm"
    @State private var selectedPassId: UUID? = nil
    @State private var followCompass: Bool = false
    @State private var now = Date()
    @State private var autoDopplerTrack: Bool = false
    @State private var lastAutoTuneTime: Date = .distantPast
    @State private var lastRecommendedStep: Int? = nil
    @State private var stepShiftNotice: String? = nil

    private let timer = Timer.publish(every: 1.0, on: .main, in: .common).autoconnect()

    /// 当前选中卫星下的所有可用频道（例如 ISS 下的 FM / APRS / SSTV）
    private var channelsForCurrentSatellite: [AmateurSatellite] {
        let list = store.satellites.filter { $0.noradId == selectedNoradId }
        return list.isEmpty ? [store.satellites[0]] : list
    }

    private var selectedSat: AmateurSatellite {
        if let match = channelsForCurrentSatellite.first(where: { $0.id == selectedSatId }) {
            return match
        }
        return channelsForCurrentSatellite[0]
    }

    /// 所有卫星（含跨段 FM 语音、SSTV 下行与 APRS）均使用 5 档多普勒记忆信道（CH-991~995）
    private var needsFiveStepChannels: Bool { true }

    private var observerCoord: CLLocationCoordinate2D {
        store.location.coordinate ?? CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737)
    }

    private func modeSummary(for noradId: Int) -> String {
        let modes = store.satellites
            .filter { $0.noradId == noradId }
            .map { sat -> String in
                if sat.isSstv { return "SSTV" }
                if sat.mode.uppercased().contains("APRS") { return "APRS" }
                return "FM"
            }
        var unique: [String] = []
        for m in modes where !unique.contains(m) { unique.append(m) }
        return unique.joined(separator: " · ")
    }

    /// 当前正在预览的过境（优先显示用户点选的那一圈，否则显示该卫星最近一圈）
    private func displayedPass(for sat: AmateurSatellite) -> SatellitePass? {
        if let pid = selectedPassId,
           let match = store.upcomingPasses.first(where: { $0.id == pid && $0.satellite.noradId == sat.noradId }) {
            return match
        }
        return store.upcomingPasses.first(where: { $0.satellite.noradId == sat.noradId })
    }

    /// 当卫星在地平线上且未手动预览其他未来过境时，实时计算完整 0°→0° 过境弧线
    private func activeTrack(for sat: AmateurSatellite, lookAngle la: SatelliteLookAngle) -> [(az: Double, el: Double)] {
        let chosen = displayedPass(for: sat)
        if la.elevationDeg >= 0 && (selectedPassId == nil || chosen?.isActiveNow == true) {
            let liveTrack = SatelliteEngine.currentPassTrack(for: sat, at: now, observer: observerCoord)
            if liveTrack.count > 1 { return liveTrack }
        }
        return chosen?.trackPoints ?? []
    }

    var body: some View {
        NavigationStack {
            List {
                // 1. 实时追踪与大尺寸天顶图
                Section("实时追踪与多普勒") {
                    LabeledContent("当前卫星", value: selectedSat.satelliteName)

                    // 选择该卫星下的频道（FM / APRS / SSTV 等）
                    Picker("选择频道", selection: $selectedSatId) {
                        ForEach(channelsForCurrentSatellite) { ch in
                            Text(ch.channelLabel).tag(ch.id)
                        }
                    }
                    .onChange(of: selectedSatId) { _ in
                        lastRecommendedStep = nil
                        stepShiftNotice = nil
                    }

                    if let la = SatelliteEngine.lookAngle(for: selectedSat, at: now, observer: observerCoord) {
                        let dl = la.dopplerDownlinkMHz(nominalMHz: selectedSat.downlinkMHz)
                        let ul = la.dopplerUplinkMHz(nominalMHz: selectedSat.uplinkMHz)
                        let trackPts = activeTrack(for: selectedSat, lookAngle: la)
                        let shownPass = displayedPass(for: selectedSat)

                        VStack(spacing: 12) {
                            // 放大版天顶图（左上角内嵌自动航向开关，独立监听指南针，流畅旋转不卡顿）
                            PolarSkyplotCard(
                                location: store.location,
                                currentAz: la.azimuthDeg,
                                currentEl: la.elevationDeg,
                                track: trackPts,
                                followCompass: $followCompass
                            )

                            if let sp = shownPass {
                                Text("\(sp.aos.formatted(date: .omitted, time: .shortened)) → \(sp.los.formatted(date: .omitted, time: .shortened)) · Max \(Int(sp.maxElevationDeg.rounded()))° (\(sp.durationSec / 60)m\(String(format: "%02d", sp.durationSec % 60))s)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }

                            // 实时参数摘要行
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(la.elevationDeg > 0 ? "地平线上" : "地平线下")
                                        .font(.caption.bold())
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background((la.elevationDeg > 0 ? Color.green : Color.gray).opacity(0.2), in: Capsule())
                                    Text(selectedSat.mode)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text(L10n.fmt("距离 %.0f km", la.rangeKm))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }

                                Text(L10n.fmt("方位 %.1f° · 仰角 %.1f°", la.azimuthDeg, la.elevationDeg))
                                    .font(.subheadline.monospacedDigit())

                                HStack {
                                    Text(L10n.fmt("下行 %.5f MHz", dl))
                                        .font(.caption.bold().monospacedDigit())
                                        .foregroundStyle(.blue)
                                    Spacer()
                                    if selectedSat.isReceiveOnly {
                                        Text("只收下行 · 推荐写入 5 档多普勒信道")
                                            .font(.caption2)
                                            .foregroundStyle(.purple)
                                    } else {
                                        let toneStr = selectedSat.toneHz != nil ? String(format: " (%.1f)", selectedSat.toneHz!) : ""
                                        Text(L10n.fmt("上行 %.5f MHz%@", ul, toneStr))
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.orange)
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 4)

                        // 仅跨段 FM 语音卫星显示 5 档多普勒切档提示卡与一键写 5 档信道
                        if needsFiveStepChannels {
                            let steps = RadioStore.buildDopplerSteps(for: selectedSat)
                            let recIdx = RadioStore.recommendedDopplerStepIndex(for: selectedSat, lookAngle: la)
                            let recStep = steps[recIdx]

                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Label(L10n.fmt("单守 5 档推荐：CH-%d · %@", recStep.channelNumber, recStep.channelName), systemImage: "dial.high.fill")
                                        .font(.caption.bold())
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Text(recStep.offsetTag)
                                        .font(.caption.bold().monospacedDigit())
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.blue.opacity(0.18), in: Capsule())
                                        .foregroundStyle(.blue)
                                }

                                HStack(spacing: 4) {
                                    ForEach(steps) { st in
                                        VStack(spacing: 2) {
                                            Text(st.offsetTag)
                                                .font(.caption2.bold().monospacedDigit())
                                            Text("\(st.channelNumber)")
                                                .font(.system(size: 9, design: .monospaced))
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 5)
                                        .background(st.stepIndex == recIdx ? Color.blue : Color.secondary.opacity(0.14),
                                                    in: RoundedRectangle(cornerRadius: 6))
                                        .foregroundStyle(st.stepIndex == recIdx ? .white : .secondary)
                                    }
                                }

                                if let notice = stepShiftNotice {
                                    Label(notice, systemImage: "iphone.radiowaves.left.and.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.orange)
                                }
                            }
                            .padding(10)
                            .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))

                            Button {
                                Task { await store.writeSatelliteDopplerChannels(for: selectedSat) }
                            } label: {
                                Label("一键写入 5 档多普勒信道 (CH-991~995)", systemImage: "square.and.arrow.down.on.square.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .disabled(!store.ble.state.isConnected || store.isBusy)
                        }

                        /* 原厂 v8.02.16 无免锁机实时调频指令，自动实时追频与单次调谐暂注释保留
                        Toggle("自动实时追频（纯听 / 同频 APRS）", isOn: $autoDopplerTrack)
                        Button { Task { await store.tuneTo(mhz: dl) } } ...
                        */
                    }
                }

                // 2. 未来 18 小时过境预告（按物理卫星显示，点击切换对应卫星）
                Section("未来 18 小时过境（仰角 ≥ 10°）") {
                    if store.upcomingPasses.isEmpty {
                        Text("暂无满足仰角条件的过境，点击右上角刷新 TLE。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(store.upcomingPasses.prefix(20)) { pass in
                            let isChosen = (selectedPassId == pass.id) || (selectedPassId == nil && displayedPass(for: selectedSat)?.id == pass.id)
                            Button {
                                selectedNoradId = pass.satellite.noradId
                                selectedPassId = pass.id
                                if !store.satellites.contains(where: { $0.id == selectedSatId && $0.noradId == pass.satellite.noradId }),
                                   let firstCh = store.satellites.first(where: { $0.noradId == pass.satellite.noradId }) {
                                    selectedSatId = firstCh.id
                                }
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            Text(pass.satellite.satelliteName)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(isChosen ? .blue : .primary)
                                            Text(modeSummary(for: pass.satellite.noradId))
                                                .font(.caption2.weight(.medium))
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(Color.secondary.opacity(0.14), in: Capsule())
                                                .foregroundStyle(.secondary)
                                            if pass.isActiveNow {
                                                Text("过境中")
                                                    .font(.caption2.bold())
                                                    .padding(.horizontal, 5)
                                                    .padding(.vertical, 1)
                                                    .background(Color.green.opacity(0.2), in: Capsule())
                                                    .foregroundStyle(.green)
                                            }
                                        }
                                        Text("\(pass.aos.formatted(date: .omitted, time: .shortened)) → \(pass.los.formatted(date: .omitted, time: .shortened)) (\(pass.durationSec / 60)m\(pass.durationSec % 60)s)")
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text(String(format: "Max %.0f°", pass.maxElevationDeg))
                                            .font(.subheadline.bold().monospacedDigit())
                                            .foregroundStyle(pass.maxElevationDeg >= 40 ? .green : .blue)
                                        Text(String(format: "AOS %.0f°", pass.aosAzimuthDeg))
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("卫星追踪")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await store.refreshSatelliteTLEs() }
                    } label: {
                        if store.tleUpdating {
                            ProgressView()
                        } else {
                            Label("更新 TLE", systemImage: "arrow.clockwise")
                        }
                    }
                }
            }
            .onReceive(timer) { t in
                now = t
                handleTick(at: t)
            }
        }
    }

    private func handleTick(at t: Date) {
        guard let la = SatelliteEngine.lookAngle(for: selectedSat, at: t, observer: observerCoord) else { return }

        if needsFiveStepChannels {
            let recIdx = RadioStore.recommendedDopplerStepIndex(for: selectedSat, lookAngle: la)
            if let prev = lastRecommendedStep, prev != recIdx, la.elevationDeg > 0 {
                let steps = RadioStore.buildDopplerSteps(for: selectedSat)
                let dirText = recIdx > prev ? L10n.tr("向右拧 1 格") : L10n.tr("向左拧 1 格")
                stepShiftNotice = L10n.fmt("请%@ → CH-%d (%@)", dirText, steps[recIdx].channelNumber, steps[recIdx].channelName)
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            }
            lastRecommendedStep = recIdx
        }

        /* 原厂 v8.02.16 暂不支持免锁机实时追频
        if autoDopplerTrack && ... { ... }
        */
    }
}

/// 独立监听 PhoneLocationManager 指南针航向的放大版天顶图卡片：
/// - 使用 GPU rotationEffect 旋转整个极坐标层，60fps 丝滑不卡顿
/// - 左上角内嵌自动航向开关图标（开启时显示当前航向角）
struct PolarSkyplotCard: View {
    @ObservedObject var location: PhoneLocationManager
    let currentAz: Double
    let currentEl: Double
    let track: [(az: Double, el: Double)]
    @Binding var followCompass: Bool
    @State private var smoothAngle: Double = 0

    var body: some View {
        ZStack(alignment: .topLeading) {
            ZStack {
                // 旋转层（包含同心圆、十字线、轨迹、卫星实时点与 N/E/S/W 方位标）
                PolarSkyplotCanvas(
                    currentAz: currentAz,
                    currentEl: currentEl,
                    track: track
                )
                .frame(width: 248, height: 248)
                .rotationEffect(.degrees(followCompass ? -smoothAngle : 0))
                .animation(.linear(duration: 0.12), value: smoothAngle)
                .animation(.easeOut(duration: 0.2), value: followCompass)

                // 跟随指南针时，正上方固定手机指向三角
                if followCompass {
                    VStack {
                        Image(systemName: "arrowtriangle.down.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.blue)
                        Spacer()
                    }
                    .frame(width: 248, height: 256)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)

            // 左上角：自动航向切换按钮
            Button {
                followCompass.toggle()
                if followCompass {
                    smoothAngle = location.headingDeg
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: followCompass ? "location.north.line.fill" : "safari")
                        .font(.system(size: 14, weight: .semibold))
                    if followCompass {
                        Text(String(format: "%.0f°", location.headingDeg))
                            .font(.caption2.bold().monospacedDigit())
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(followCompass ? Color.blue : Color(.tertiarySystemGroupedBackground), in: Capsule())
                .foregroundStyle(followCompass ? .white : .primary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.tr("天顶图跟随指南针"))
        }
        .onChange(of: location.headingDeg) { newHeading in
            guard followCompass else { return }
            // 最短角差连续更新，避免 359° ↔ 0° 反转整圈
            var delta = (newHeading - smoothAngle).truncatingRemainder(dividingBy: 360.0)
            if delta > 180 { delta -= 360 }
            if delta < -180 { delta += 360 }
            smoothAngle += delta
        }
    }
}

private struct PolarSkyplotCanvas: View {
    let currentAz: Double
    let currentEl: Double
    let track: [(az: Double, el: Double)]

    var body: some View {
        ZStack {
            Canvas { ctx, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let radius = min(size.width, size.height) / 2 - 18

                // 0° / 30° / 60° 仰角同心圆
                for frac in [1.0, 2.0 / 3.0, 1.0 / 3.0] {
                    let r = radius * frac
                    let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
                    ctx.stroke(Path(ellipseIn: rect), with: .color(.secondary.opacity(0.3)), lineWidth: 1)
                }

                // 南北 / 东西十字线
                for deg in [0.0, 90.0] {
                    let rad = (deg - 90.0) * .pi / 180.0
                    let dx = radius * CGFloat(cos(rad))
                    let dy = radius * CGFloat(sin(rad))
                    var line = Path()
                    line.move(to: CGPoint(x: center.x - dx, y: center.y - dy))
                    line.addLine(to: CGPoint(x: center.x + dx, y: center.y + dy))
                    ctx.stroke(line, with: .color(.secondary.opacity(0.22)), lineWidth: 1)
                }

                // 过境轨迹弧线
                if track.count > 1 {
                    var path = Path()
                    for (i, pt) in track.enumerated() {
                        let p = project(az: pt.az, el: pt.el, center: center, radius: radius)
                        if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
                    }
                    ctx.stroke(path, with: .color(.blue.opacity(0.8)), lineWidth: 2.5)

                    // AOS 起点绿点 / LOS 终点红点
                    if let first = track.first {
                        let p = project(az: first.az, el: first.el, center: center, radius: radius)
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x - 3.5, y: p.y - 3.5, width: 7, height: 7)), with: .color(.green))
                    }
                    if let last = track.last {
                        let p = project(az: last.az, el: last.el, center: center, radius: radius)
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x - 3.5, y: p.y - 3.5, width: 7, height: 7)), with: .color(.red))
                    }
                }

                // 实时卫星位置（地平线上显示）
                if currentEl >= 0 {
                    let p = project(az: currentAz, el: currentEl, center: center, radius: radius)
                    let halo = CGRect(x: p.x - 9, y: p.y - 9, width: 18, height: 18)
                    ctx.fill(Path(ellipseIn: halo), with: .color(.orange.opacity(0.28)))
                    let dot = CGRect(x: p.x - 5.5, y: p.y - 5.5, width: 11, height: 11)
                    ctx.fill(Path(ellipseIn: dot), with: .color(.orange))
                    ctx.stroke(Path(ellipseIn: dot), with: .color(.white), lineWidth: 1.5)
                }
            }

            // N/E/S/W 方位标识
            GeometryReader { geo in
                let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
                let r = min(geo.size.width, geo.size.height) / 2 - 6
                let labels: [(String, Double)] = [("N", 0), ("E", 90), ("S", 180), ("W", 270)]
                ForEach(labels, id: \.0) { item in
                    let angle = (item.1 - 90.0) * .pi / 180.0
                    Text(item.0)
                        .font(.system(size: 11, weight: item.0 == "N" ? .bold : .semibold))
                        .foregroundStyle(item.0 == "N" ? .red : .secondary)
                        .position(
                            x: center.x + r * CGFloat(cos(angle)),
                            y: center.y + r * CGFloat(sin(angle))
                        )
                }
            }
        }
    }

    private func project(az: Double, el: Double, center: CGPoint, radius: CGFloat) -> CGPoint {
        let r = radius * CGFloat(max(0, 90.0 - el) / 90.0)
        let rad = (az - 90.0) * .pi / 180.0
        return CGPoint(x: center.x + r * CGFloat(cos(rad)), y: center.y + r * CGFloat(sin(rad)))
    }
}
