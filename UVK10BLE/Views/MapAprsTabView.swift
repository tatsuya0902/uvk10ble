import SwiftUI
import MapKit
import UIKit

/// WGS-84 ↔ GCJ-02（火星坐标）纠偏工具，参考 KAPRS，仅对中国大陆区域生效，境外原样返回。
/// 策略：App 内部（APRS-IS、RF 信标、卫星轨道、GPS）统一使用真实 WGS-84，仅在渲染到 Apple Maps 时转换。
enum ChinaGeo {
    private static let a = 6_378_245.0
    private static let ee = 0.006_693_421_622_965_943

    static func outOfChina(_ lat: Double, _ lon: Double) -> Bool {
        lon < 72.004 || lon > 137.8347 || lat < 0.8293 || lat > 55.8271
    }

    private static func tLat(_ x: Double, _ y: Double) -> Double {
        var r = -100 + 2 * x + 3 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x))
        r += (20 * sin(6 * x * Double.pi) + 20 * sin(2 * x * Double.pi)) * 2 / 3
        r += (20 * sin(y * Double.pi) + 40 * sin(y / 3 * Double.pi)) * 2 / 3
        r += (160 * sin(y / 12 * Double.pi) + 320 * sin(y * Double.pi / 30)) * 2 / 3
        return r
    }

    private static func tLon(_ x: Double, _ y: Double) -> Double {
        var r = 300 + x + 2 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x))
        r += (20 * sin(6 * x * Double.pi) + 20 * sin(2 * x * Double.pi)) * 2 / 3
        r += (20 * sin(x * Double.pi) + 40 * sin(x / 3 * Double.pi)) * 2 / 3
        r += (150 * sin(x / 12 * Double.pi) + 300 * sin(x / 30 * Double.pi)) * 2 / 3
        return r
    }

    /// WGS-84 → GCJ-02（仅中国区域纠偏，用于将真实 APRS 坐标绘制到 Apple Maps）
    static func wgs2gcj(_ c: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        if outOfChina(c.latitude, c.longitude) { return c }
        var dLat = tLat(c.longitude - 105, c.latitude - 35)
        var dLon = tLon(c.longitude - 105, c.latitude - 35)
        let radLat = c.latitude / 180 * .pi
        var magic = sin(radLat)
        magic = 1 - ee * magic * magic
        let sqrtMagic = sqrt(magic)
        dLat = (dLat * 180) / ((a * (1 - ee)) / (magic * sqrtMagic) * .pi)
        dLon = (dLon * 180) / (a / sqrtMagic * cos(radLat) * .pi)
        return CLLocationCoordinate2D(latitude: c.latitude + dLat, longitude: c.longitude + dLon)
    }

    /// GCJ-02 → WGS-84（近似逆转换，误差约 1m，用于将地图中心还原为 WGS-84 订阅 APRS-IS）
    static func gcj2wgs(_ c: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        if outOfChina(c.latitude, c.longitude) { return c }
        let g = wgs2gcj(c)
        return CLLocationCoordinate2D(latitude: c.latitude * 2 - g.latitude,
                                      longitude: c.longitude * 2 - g.longitude)
    }
}

enum AprsSubTab: String, CaseIterable, Identifiable {
    case map      = "地图"
    case monitor  = "Monitor"
    case messages = "消息"
    case tnc      = "TNC"
    var id: String { rawValue }
}

struct MapStationAnnotation: Identifiable, Equatable {
    let id: String
    let callsign: String
    let latitude: Double
    let longitude: Double
    let comment: String
    let isRF: Bool
    let timeText: String
    let symbolTable: String?
    let symbolCode: String?
    let symbolStyle: AprsSymbolStyle

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    /// 用于 Apple Maps 显示的坐标（中国区域自动转为 GCJ-02，境外保持原 WGS-84）
    var mapCoordinate: CLLocationCoordinate2D {
        ChinaGeo.wgs2gcj(coordinate)
    }
}

/// 高性能原生 UIKit MKMapView 封装：
/// - 缩放与平移完全在 UIKit 渲染，60–120 fps 不卡顿
/// - 增量 diff 标注，不随单条数据包重建全图
/// - displayPriority = .required，完整显示区域内全部站点不隐藏
private final class AprsStationMKAnnotation: NSObject, MKAnnotation {
    let id: String
    @objc dynamic var coordinate: CLLocationCoordinate2D
    var station: MapStationAnnotation

    init(station: MapStationAnnotation) {
        self.id = station.id
        self.coordinate = station.mapCoordinate
        self.station = station
        super.init()
    }
}

private enum AprsPinImageCache {
    private static var cache: [String: UIImage] = [:]

    static func pinImage(for st: MapStationAnnotation) -> UIImage {
        let key = "\(st.symbolTable ?? "/")|\(st.symbolCode ?? ".")|\(st.callsign)|\(st.isRF ? 1 : 0)"
        if let cached = cache[key] { return cached }

        let iconSize: CGFloat = 28
        let font = UIFont.monospacedSystemFont(ofSize: 10, weight: .semibold)
        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: UIColor.label
        ]
        let textSize = (st.callsign as NSString).size(withAttributes: labelAttrs)
        let pillW = ceil(textSize.width) + 8
        let pillH = ceil(textSize.height) + 3
        let totalW = max(iconSize + 6, pillW + 2)
        let totalH = iconSize + 4 + pillH + 2

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: totalW, height: totalH))
        let img = renderer.image { ctx in
            let iconRect = CGRect(x: (totalW - iconSize) / 2, y: 2, width: iconSize, height: iconSize)

            if let sprite = AprsSymbolSprites.image(table: st.symbolTable, code: st.symbolCode) {
                sprite.draw(in: iconRect)
                if let ov = st.symbolStyle.overlay {
                    let ovFont = UIFont.monospacedSystemFont(ofSize: 11, weight: .heavy)
                    let shadow = NSShadow()
                    shadow.shadowColor = UIColor.black
                    shadow.shadowBlurRadius = 2
                    let ovAttrs: [NSAttributedString.Key: Any] = [
                        .font: ovFont,
                        .foregroundColor: UIColor.white,
                        .shadow: shadow
                    ]
                    let ovSize = (ov as NSString).size(withAttributes: ovAttrs)
                    let ovPt = CGPoint(
                        x: iconRect.midX - ovSize.width / 2,
                        y: iconRect.midY - ovSize.height / 2
                    )
                    (ov as NSString).draw(at: ovPt, withAttributes: ovAttrs)
                }
            } else {
                UIColor.systemBlue.setFill()
                UIBezierPath(ovalIn: iconRect.insetBy(dx: 3, dy: 3)).fill()
            }

            if st.isRF {
                UIColor.systemOrange.setStroke()
                let ring = UIBezierPath(ovalIn: iconRect.insetBy(dx: -1, dy: -1))
                ring.lineWidth = 2.2
                ring.stroke()
            }

            // 呼号胶囊底
            let pillRect = CGRect(x: (totalW - pillW) / 2, y: iconRect.maxY + 2, width: pillW, height: pillH)
            let pillPath = UIBezierPath(roundedRect: pillRect, cornerRadius: pillH / 2)
            UIColor.systemBackground.withAlphaComponent(0.88).setFill()
            pillPath.fill()
            UIColor.separator.withAlphaComponent(0.5).setStroke()
            pillPath.lineWidth = 0.6
            pillPath.stroke()

            let textPt = CGPoint(
                x: pillRect.midX - textSize.width / 2,
                y: pillRect.midY - textSize.height / 2
            )
            (st.callsign as NSString).draw(at: textPt, withAttributes: labelAttrs)
        }

        if cache.count > 1600 { cache.removeAll(keepingCapacity: true) }
        cache[key] = img
        return img
    }
}

private struct AprsNativeMapView: UIViewRepresentable {
    let stations: [MapStationAnnotation]
    let revision: Int
    @Binding var centerRequest: CLLocationCoordinate2D?
    @Binding var currentMapCenter: CLLocationCoordinate2D
    var onSelect: (MapStationAnnotation?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView(frame: .zero)
        map.delegate = context.coordinator
        map.showsUserLocation = true
        map.showsCompass = true
        map.showsScale = true
        map.isRotateEnabled = false
        let initial = MKCoordinateRegion(
            center: ChinaGeo.wgs2gcj(currentMapCenter),
            span: MKCoordinateSpan(latitudeDelta: 0.5, longitudeDelta: 0.5)
        )
        map.setRegion(initial, animated: false)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        context.coordinator.parent = self

        // 仅在显式请求定位/居中时移动视角，绝不干扰用户手势缩放平移
        if let target = centerRequest {
            let reg = MKCoordinateRegion(
                center: ChinaGeo.wgs2gcj(target),
                span: MKCoordinateSpan(latitudeDelta: 0.4, longitudeDelta: 0.4)
            )
            map.setRegion(reg, animated: true)
            DispatchQueue.main.async {
                self.centerRequest = nil
            }
        }

        // 增量同步标注（仅增删改发生变化的站点，不闪屏不卡顿）
        context.coordinator.syncAnnotations(on: map, stations: stations)
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: AprsNativeMapView
        private var existing: [String: AprsStationMKAnnotation] = [:]

        init(parent: AprsNativeMapView) {
            self.parent = parent
        }

        func syncAnnotations(on map: MKMapView, stations: [MapStationAnnotation]) {
            var incoming: [String: MapStationAnnotation] = [:]
            incoming.reserveCapacity(stations.count)
            for st in stations { incoming[st.id] = st }

            var toRemove: [MKAnnotation] = []
            for (id, ann) in existing where incoming[id] == nil {
                toRemove.append(ann)
                existing.removeValue(forKey: id)
            }
            if !toRemove.isEmpty {
                map.removeAnnotations(toRemove)
            }

            var toAdd: [MKAnnotation] = []
            for (id, st) in incoming {
                if let ann = existing[id] {
                    let moved = abs(ann.station.latitude - st.latitude) > 1e-5 || abs(ann.station.longitude - st.longitude) > 1e-5
                    let visualChanged = ann.station.symbolTable != st.symbolTable
                        || ann.station.symbolCode != st.symbolCode
                        || ann.station.isRF != st.isRF
                        || ann.station.callsign != st.callsign
                    ann.station = st
                    if moved {
                        UIView.animate(withDuration: 0.25) {
                            ann.coordinate = st.mapCoordinate
                        }
                    }
                    if visualChanged, let view = map.view(for: ann) {
                        let img = AprsPinImageCache.pinImage(for: st)
                        view.image = img
                        view.bounds.size = img.size
                        view.setNeedsDisplay()
                    }
                } else {
                    let ann = AprsStationMKAnnotation(station: st)
                    existing[id] = ann
                    toAdd.append(ann)
                }
            }
            if !toAdd.isEmpty {
                map.addAnnotations(toAdd)
            }
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let ann = annotation as? AprsStationMKAnnotation else { return nil }
            let reuseId = "AprsPin"
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: reuseId)
                ?? MKAnnotationView(annotation: ann, reuseIdentifier: reuseId)
            view.annotation = ann
            view.canShowCallout = false
            view.displayPriority = .required
            view.collisionMode = .none
            view.image = AprsPinImageCache.pinImage(for: ann.station)
            view.centerOffset = CGPoint(x: 0, y: -4)
            return view
        }

        func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
            if let ann = view.annotation as? AprsStationMKAnnotation {
                parent.onSelect(ann.station)
            }
        }

        func mapView(_ mapView: MKMapView, didDeselect view: MKAnnotationView) {
            parent.onSelect(nil)
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            let c = ChinaGeo.gcj2wgs(mapView.region.center)
            DispatchQueue.main.async {
                self.parent.currentMapCenter = c
            }
        }
    }
}

struct MapAprsTabView: View {
    @EnvironmentObject var store: RadioStore
    @State private var subTab: AprsSubTab = .map
    @State private var mapCenter = CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737)
    @State private var centerRequest: CLLocationCoordinate2D? = nil
    @State private var didInitialCenter: Bool = false
    @State private var selectedStation: MapStationAnnotation?
    @State private var monitorFilter: AprsPacketType? = nil
    @State private var msgRecipient: String = ""
    @State private var msgDraft: String = ""
    @State private var customRawInfo: String = ">UV-K10 Pro BLE QRV"

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("APRS 子视图", selection: $subTab) {
                    ForEach(AprsSubTab.allCases) { tab in
                        Text(LocalizedStringKey(tab.rawValue)).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)

                switch subTab {
                case .map:
                    aprsMapBody
                case .monitor:
                    aprsMonitorBody
                case .messages:
                    aprsMessagesBody
                case .tnc:
                    aprsTncBody
                }
            }
            .navigationTitle("APRS")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        store.showBleSheet = true
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(store.ble.state.isConnected ? Color.green : Color.gray)
                                .frame(width: 8, height: 8)
                            Text(store.ble.state.isConnected ? "已连" : "BLE")
                                .font(.caption.weight(.semibold))
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if subTab == .map {
                        HStack(spacing: 10) {
                            Menu {
                                ForEach([15, 30, 60, 180, 360, 720, 1440], id: \.self) { mins in
                                    Button {
                                        store.mapStationMaxAgeMinutes = mins
                                    } label: {
                                        HStack {
                                            Text(ageWindowLabel(mins))
                                            if store.mapStationMaxAgeMinutes == mins { Image(systemName: "checkmark") }
                                        }
                                    }
                                }
                            } label: {
                                Label(ageWindowShort(store.mapStationMaxAgeMinutes), systemImage: "clock")
                                    .font(.caption.weight(.medium))
                            }

                            Menu {
                                ForEach([50, 150, 300, 500], id: \.self) { km in
                                    Button {
                                        store.aprsIsRadiusKm = km
                                        store.connectIgate(center: mapCenter)
                                    } label: {
                                        HStack {
                                            Text(L10n.fmt("IS 订阅半径 %d km", km))
                                            if store.aprsIsRadiusKm == km { Image(systemName: "checkmark") }
                                        }
                                    }
                                }
                            } label: {
                                Label("\(store.aprsIsRadiusKm)km", systemImage: "scope")
                                    .font(.caption.weight(.medium))
                            }
                        }
                    } else {
                        Button {
                            Task { await store.sendPositionBeacon() }
                        } label: {
                            Image(systemName: "paperplane.fill")
                        }
                        .disabled(!store.ble.state.isConnected)
                    }
                }
            }
            .onAppear {
                if !didInitialCenter, let c = store.location.coordinate {
                    didInitialCenter = true
                    mapCenter = c
                    centerRequest = c
                }
            }
            .onReceive(store.location.$coordinate.compactMap { $0 }.first()) { c in
                if !didInitialCenter {
                    didInitialCenter = true
                    mapCenter = c
                    centerRequest = c
                }
            }
        }
    }

    private func ageWindowShort(_ mins: Int) -> String {
        mins < 60 ? "\(mins)m" : "\(mins / 60)h"
    }

    private func ageWindowLabel(_ mins: Int) -> String {
        if mins < 60 {
            return L10n.fmt("最近 %d 分钟", mins)
        }
        return L10n.fmt("最近 %d 小时", mins / 60)
    }

    // MARK: - Sub-tab 1: Map（仅显示所选时间窗口内的 APRS-IS 缓存/实时站点与电台 RF 站点）

    private var mergedAnnotations: [MapStationAnnotation] {
        let cutoff = Date().addingTimeInterval(-Double(store.mapStationMaxAgeMinutes) * 60.0)
        var map: [String: MapStationAnnotation] = [:]
        map.reserveCapacity(store.isStations.count + 32)
        // 1. 来自 APRS-IS 实时流与本地缓存的站点（按所选时间窗口过滤）
        for (key, pkt) in store.isStations {
            guard pkt.timestamp >= cutoff, let lat = pkt.latitude, let lon = pkt.longitude else { continue }
            let style = AprsSymbolStyle.resolve(table: pkt.symbolTable?.value, code: pkt.symbolCode?.value, isRF: false)
            map[key] = MapStationAnnotation(
                id: key,
                callsign: pkt.mapDisplayName,
                latitude: lat,
                longitude: lon,
                comment: pkt.comment,
                isRF: false,
                timeText: pkt.timestamp.formatted(date: .omitted, time: .shortened),
                symbolTable: pkt.symbolTable?.value,
                symbolCode: pkt.symbolCode?.value,
                symbolStyle: style
            )
        }
        // 2. 本地 RF 实收站点优先高亮（同样按时间窗口过滤）
        for pkt in store.packets where pkt.direction == .rx && pkt.timestamp >= cutoff && pkt.latitude != nil && pkt.longitude != nil {
            let key = pkt.mapDisplayName
            if map[key]?.isRF == true { continue }
            let style = AprsSymbolStyle.resolve(table: pkt.symbolTable?.value, code: pkt.symbolCode?.value, isRF: true)
            map[key] = MapStationAnnotation(
                id: key,
                callsign: key,
                latitude: pkt.latitude!,
                longitude: pkt.longitude!,
                comment: pkt.comment,
                isRF: true,
                timeText: pkt.timestamp.formatted(date: .omitted, time: .shortened),
                symbolTable: pkt.symbolTable?.value,
                symbolCode: pkt.symbolCode?.value,
                symbolStyle: style
            )
        }
        return Array(map.values)
    }

    private var aprsMapBody: some View {
        ZStack(alignment: .bottom) {
            AprsNativeMapView(
                stations: mergedAnnotations,
                revision: store.mapStationsVersion,
                centerRequest: $centerRequest,
                currentMapCenter: $mapCenter,
                onSelect: { st in
                    selectedStation = st
                }
            )
            .ignoresSafeArea(edges: .bottom)

            VStack(spacing: 8) {
                if let st = selectedStation {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(st.callsign).font(.headline.monospaced())
                                Text(st.isRF ? "RF 直收" : "APRS-IS")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background((st.isRF ? Color.orange : Color.blue).opacity(0.18), in: Capsule())
                                Text(st.symbolStyle.codeText)
                                    .font(.caption2.monospaced())
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(Color.secondary.opacity(0.16), in: Capsule())
                            }
                            if !st.comment.isEmpty {
                                Text(st.comment)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            Text(String(format: "%.4f, %.4f · %@", st.latitude, st.longitude, st.timeText))
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            msgRecipient = st.callsign
                            subTab = .messages
                        } label: {
                            Text("发消息").foregroundStyle(.white)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        Button { selectedStation = nil } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                    }
                    .padding(12)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                    .padding(.horizontal)
                }

                HStack(spacing: 10) {
                    Button {
                        if let c = store.location.coordinate {
                            centerRequest = c
                        }
                    } label: {
                        Image(systemName: "location.fill")
                            .padding(10)
                            .background(.regularMaterial, in: Circle())
                    }

                    Button {
                        store.connectIgate(center: mapCenter)
                    } label: {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(store.aprsIs.state == .logged ? Color.green : Color.gray)
                                .frame(width: 7, height: 7)
                            Text(store.aprsIs.state == .logged
                                 ? L10n.fmt("IS 在线 (%d 站)", mergedAnnotations.count)
                                 : L10n.tr("连接 APRS-IS"))
                                .font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(.regularMaterial, in: Capsule())
                    }

                    Spacer()

                    Button {
                        Task { await store.sendPositionBeacon() }
                    } label: {
                        Label("发信标", systemImage: "paperplane.fill")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(store.ble.state.isConnected ? Color.blue : Color.gray, in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .disabled(!store.ble.state.isConnected)
                }
                .padding(.horizontal)
                .padding(.bottom, 10)
            }
        }
    }

    // MARK: - Sub-tab 2: Monitor

    private var filteredPackets: [AprsPacket] {
        guard let f = monitorFilter else { return store.packets }
        return store.packets.filter { $0.type == f }
    }

    private var aprsMonitorBody: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    filterChip(L10n.tr("全部"), selected: monitorFilter == nil) { monitorFilter = nil }
                    ForEach(AprsPacketType.allCases, id: \.self) { t in
                        filterChip(L10n.tr(t.rawValue), selected: monitorFilter == t) { monitorFilter = t }
                    }
                    Button {
                        Task { await store.syncRadioAprsLog() }
                    } label: {
                        Label("拉取机内日志", systemImage: "arrow.down.circle")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!store.ble.state.isConnected || store.isBusy)
                }
                .padding(.horizontal)
                .padding(.vertical, 6)
            }

            if filteredPackets.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "waveform.path.ecg")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("暂无 APRS 监听记录")
                        .foregroundStyle(.secondary)
                    Text("连接电台或 APRS-IS 后，收到的帧会实时显示在这里")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    Spacer()
                }
            } else {
                List(filteredPackets) { pkt in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(pkt.direction == .net ? "IS" : pkt.direction.rawValue)
                                .font(.caption2.bold())
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(badgeColor(pkt.direction).opacity(0.2), in: RoundedRectangle(cornerRadius: 4))
                            Text(pkt.source)
                                .font(.subheadline.bold().monospaced())
                            Text(LocalizedStringKey(pkt.type.rawValue))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(pkt.timestamp.formatted(date: .omitted, time: .standard))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Text(pkt.tnc2Line)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    .padding(.vertical, 2)
                }
                .listStyle(.plain)
            }
        }
    }

    private func badgeColor(_ dir: AprsPacket.Direction) -> Color {
        switch dir {
        case .rx: return .green
        case .tx: return .blue
        case .net: return .purple
        }
    }

    private func filterChip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(selected ? Color.accentColor : Color.secondary.opacity(0.15), in: Capsule())
            .foregroundStyle(selected ? .white : .primary)
    }

    // MARK: - Sub-tab 3: Messages

    private var messagePackets: [AprsPacket] {
        store.packets.filter { $0.type == .message }
    }

    private var aprsMessagesBody: some View {
        VStack(spacing: 0) {
            if messagePackets.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "message.badge.waveform")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("暂无 APRS 消息")
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            } else {
                List(messagePackets) { msg in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("\(msg.source) → \(msg.messageTo ?? "?")")
                                .font(.subheadline.bold().monospaced())
                            Spacer()
                            Text(msg.timestamp.formatted(date: .omitted, time: .shortened))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Text(msg.messageText ?? msg.info)
                            .font(.body)
                    }
                }
                .listStyle(.plain)
            }

            Divider()
            VStack(spacing: 8) {
                HStack {
                    TextField("目标呼号 (如 NOCALL-7)", text: $msgRecipient)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .textFieldStyle(.roundedBorder)
                }
                HStack {
                    TextField("输入 APRS 消息内容…", text: $msgDraft)
                        .textFieldStyle(.roundedBorder)
                    Button {
                        let to = msgRecipient.trimmingCharacters(in: .whitespacesAndNewlines)
                        let txt = msgDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !to.isEmpty, !txt.isEmpty else { return }
                        msgDraft = ""
                        Task { await store.sendAprsMessage(to: to, text: txt) }
                    } label: {
                        Text("发送").foregroundStyle(.white)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!store.ble.state.isConnected || msgRecipient.isEmpty || msgDraft.isEmpty)
                }
            }
            .padding()
            .background(.ultraThinMaterial)
        }
    }

    // MARK: - Sub-tab 4: TNC Console

    private var aprsTncBody: some View {
        Form {
            Section("BLE TNC 状态（无音频流，纯 AX.25 帧透传）") {
                LabeledContent("本台呼号", value: store.aprsConfig.fullCallsign)
                LabeledContent("转发路径", value: store.aprsConfig.path.isEmpty ? "直发" : store.aprsConfig.path)
                LabeledContent("RF 收 / 发帧", value: "RX \(store.tncRxCount) / TX \(store.tncTxCount)")
            }

            Section {
                Toggle("自动推送收到帧到 APRS 主干网 (RX-iGate)", isOn: $store.igateEnabled)

                HStack {
                    Text("主干网状态")
                    Spacer()
                    HStack(spacing: 6) {
                        Circle()
                            .fill(store.aprsIs.state == .logged ? (store.aprsIs.verified ? Color.green : Color.orange) : Color.gray)
                            .frame(width: 8, height: 8)
                        Text(store.aprsIs.state == .logged
                             ? (store.aprsIs.verified
                                ? L10n.fmt("已验证 · %@", store.aprsIs.serverName ?? store.aprsIs.activeHost)
                                : (store.aprsIs.readOnlyMode
                                   ? L10n.fmt("只读在线 · %@", store.aprsIs.serverName ?? store.aprsIs.activeHost)
                                   : L10n.tr("已连(未验证)")))
                             : L10n.tr(store.aprsIs.state.rawValue))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }

                HStack {
                    Text("APRS-IS 呼号")
                    Spacer()
                    TextField(store.aprsConfig.fullCallsign, text: $store.igateCallsign)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .multilineTextAlignment(.trailing)
                        .font(.body.monospaced())
                }

                Picker("APRS-IS 服务器", selection: $store.igateServer) {
                    Text("自动选择 (推荐)").tag("auto")
                    Text("rotate.aprs2.net").tag("rotate.aprs2.net")
                    Text("china.aprs2.net").tag("china.aprs2.net")
                    Text("asia.aprs2.net").tag("asia.aprs2.net")
                    Text("euro.aprs2.net").tag("euro.aprs2.net")
                    Text("noam.aprs2.net").tag("noam.aprs2.net")
                }

                LabeledContent("自动计算 Passcode", value: "\(AprsIsClient.passcode(for: store.effectiveIgateCallsign))")
                LabeledContent("已推送主干网 / 已收 IS", value: "\(store.aprsIs.gatedCount) / \(store.aprsIs.rxCount)")

                if let err = store.aprsIs.lastError {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                HStack(spacing: 10) {
                    Button {
                        store.connectIgate(center: mapCenter)
                    } label: {
                        Label(store.aprsIs.state == .logged ? "重连主干网" : "连接主干网", systemImage: "network")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    if store.aprsIs.state != .off {
                        Button("断开", role: .destructive) {
                            store.aprsIs.disconnect()
                        }
                        .buttonStyle(.bordered)
                    }
                }
            } header: {
                Text("APRS 主干网 (APRS-IS :14580)")
            } footer: {
                Text("开启后，电台经蓝牙推送来的有效 RF 帧将自动上传至主干网，同时主干网订阅半径内的实时站点会直接显示在地图上。")
            }

            Section("快捷信标与自定义帧") {
                Button {
                    Task { await store.sendPositionBeacon() }
                } label: {
                    Label("立即发射位置信标", systemImage: "location.north.circle.fill")
                }
                .disabled(!store.ble.state.isConnected)

                TextField("APRS Info 字段（如 >Status）", text: $customRawInfo)
                    .font(.footnote.monospaced())
                    .autocorrectionDisabled()
                Button {
                    Task { await store.sendAprsInfo(customRawInfo) }
                } label: {
                    Label("发射自定义 AX.25 帧", systemImage: "paperplane")
                }
                .disabled(!store.ble.state.isConnected || customRawInfo.isEmpty)
            }

            Section("电台同步") {
                Button {
                    Task { await store.syncRadioAprsLog() }
                } label: {
                    Label("读取电台历史 APRS 记录", systemImage: "tray.and.arrow.down")
                }
                .disabled(!store.ble.state.isConnected || store.isBusy)
            }
        }
    }
}
