import SwiftUI
import UniformTypeIdentifiers

/// 电台设置页（独立写设置标签）：BLE 连接设置、原厂 0x13000/0x1E000 完整设置、设置备份/直传、校准文件备份与整片 2MB Flash 备份
struct SettingsTabView: View {
    @EnvironmentObject var store: RadioStore
    @EnvironmentObject var loc: LocalizationManager
    @State private var showLogs: Bool = false

    // 文件导入/导出状态
    @State private var showExporter: Bool = false
    @State private var exportDoc: BinaryBackupDocument = BinaryBackupDocument()
    @State private var exportFilename: String = "k10_backup.bin"
    @State private var exportContentType: UTType = .data
    @State private var showSettingsImporter: Bool = false
    @State private var importSettingsAndUpload: Bool = false

    private static let aprsFilterLabels: [(bit: Int, name: String)] = [
        (0, "POS (位置)"), (1, "MIC-E"), (2, "MSG (消息)"), (3, "OBJ (对象)"),
        (4, "ITEM (条目)"), (5, "WX (气象)"), (6, "NMEA"), (7, "STAT (状态)")
    ]

    var body: some View {
        NavigationStack {
            Form {
                // 1. BLE 连接设置（置顶入口按钮，点击弹窗）
                Section("BLE 连接设置") {
                    Button {
                        store.showBleSheet = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: store.ble.state.isConnected ? "dot.radiowaves.left.and.right" : "antenna.radiowaves.left.and.right")
                                .font(.title3)
                                .foregroundStyle(store.ble.state.isConnected ? .green : .blue)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("蓝牙连接管理")
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.primary)
                                Text(store.ble.state.displayText)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(store.ble.state.isConnected ? "已连接" : "去连接")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(store.ble.state.isConnected ? .green : .blue)
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }

                    LabeledContent("当前协议模式", value: L10n.tr(store.ble.firmwareProfile.rawValue))
                }

                // 语言设置（支持跟随系统或手动切换简/繁/英/法/西/日）
                Section("语言设置") {
                    Picker("应用语言", selection: $loc.language) {
                        ForEach(AppLanguage.allCases) { lang in
                            Text(lang.displayName).tag(lang)
                        }
                    }
                }

                // 2. 设置读写与离线备份/直传
                Section("电台设置读写与文件备份") {
                    HStack(spacing: 10) {
                        Button {
                            Task { await store.readRadioSettings() }
                        } label: {
                            Label("读取设置", systemImage: "arrow.down.doc.fill")
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity, minHeight: 28)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.roundedRectangle(radius: 10))
                        .disabled(!store.ble.state.isConnected || store.isBusy)

                        Button {
                            Task { await store.writeRadioSettings() }
                        } label: {
                            Label("写入电台", systemImage: "arrow.up.doc.fill")
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity, minHeight: 28)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.roundedRectangle(radius: 10))
                        .disabled(!store.ble.state.isConnected || store.isBusy)
                    }

                    HStack(spacing: 8) {
                        Button {
                            store.saveOfflineSettings()
                            exportDoc = store.makeSettingsBackupDocument()
                            exportFilename = "k10_settings_\(K10BackupCodec.dateStamp()).json"
                            exportContentType = .json
                            showExporter = true
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.callout)
                                Text("备份设置")
                                    .font(.caption2.weight(.medium))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.72)
                            }
                            .frame(maxWidth: .infinity, minHeight: 42)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.roundedRectangle(radius: 10))

                        Button {
                            importSettingsAndUpload = false
                            showSettingsImporter = true
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: "doc.badge.gearshape")
                                    .font(.callout)
                                Text("导入离线改写")
                                    .font(.caption2.weight(.medium))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.72)
                            }
                            .frame(maxWidth: .infinity, minHeight: 42)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.roundedRectangle(radius: 10))

                        Button {
                            importSettingsAndUpload = true
                            showSettingsImporter = true
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: "arrow.up.doc")
                                    .font(.callout)
                                Text("文件直传")
                                    .font(.caption2.weight(.medium))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.72)
                            }
                            .frame(maxWidth: .infinity, minHeight: 42)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.roundedRectangle(radius: 10))
                        .disabled(!store.ble.state.isConnected || store.isBusy)
                    }

                    if store.isBusy {
                        ProgressView(value: store.progress)
                    }
                }

                // 3. 基本设置 (Manual Menu 1: General)
                Section("General Settings") {
                    Stepper(L10n.fmt("Battery Save (1-1 SAVE): %d", store.stockSettings.batterySave), value: $store.stockSettings.batterySave, in: 0...4)
                    Stepper(L10n.fmt("Backlight (1-2 ABR): %d", store.stockSettings.backlightSec), value: $store.stockSettings.backlightSec, in: 0...11)
                    Toggle("Key Beep (1-3 BEEP)", isOn: $store.stockSettings.keyBeep)
                    Picker("Channel Display (1-4 MDF)", selection: $store.stockSettings.channelDisplayMode) {
                        Text("Frequency").tag(0)
                        Text("Channel Number").tag(1)
                        Text("Channel Name").tag(2)
                    }
                    Toggle("Auto Keypad Lock (1-5 AUTOLK)", isOn: $store.stockSettings.autoKeyLock)
                    Stepper(L10n.fmt("MIC Gain (1-6 MIC): %d", store.stockSettings.micGain + 1), value: $store.stockSettings.micGain, in: 0...4)
                    Picker("Power-On Display (1-7 PONMSG)", selection: $store.stockSettings.powerOnDisplay) {
                        ForEach(K10PowerOnDisplay.allCases) { m in Text(m.label).tag(m) }
                    }
                    Stepper(L10n.fmt("Menu Timeout (1-8): %ds", store.stockSettings.menuTimeoutSec), value: $store.stockSettings.menuTimeoutSec, in: 8...200, step: 4)

                    Picker("Side Key 1 Short (1-9)", selection: $store.stockSettings.sideKey1Short) {
                        ForEach(0..<K10StockSettings.sideKeyNames.count, id: \.self) { i in
                            Text(K10StockSettings.sideKeyNames[i]).tag(i)
                        }
                    }
                    Picker("Side Key 1 Long (1-10)", selection: $store.stockSettings.sideKey1Long) {
                        ForEach(0..<K10StockSettings.sideKeyNames.count, id: \.self) { i in
                            Text(K10StockSettings.sideKeyNames[i]).tag(i)
                        }
                    }
                    Picker("Side Key 2 Short (1-11)", selection: $store.stockSettings.sideKey2Short) {
                        ForEach(0..<K10StockSettings.sideKeyNames.count, id: \.self) { i in
                            Text(K10StockSettings.sideKeyNames[i]).tag(i)
                        }
                    }
                    Picker("Side Key 2 Long (1-12)", selection: $store.stockSettings.sideKey2Long) {
                        ForEach(0..<K10StockSettings.sideKeyNames.count, id: \.self) { i in
                            Text(K10StockSettings.sideKeyNames[i]).tag(i)
                        }
                    }
                    Picker("Side Key 3 Short (1-13)", selection: $store.stockSettings.sideKey3Short) {
                        ForEach(0..<K10StockSettings.sideKeyNames.count, id: \.self) { i in
                            Text(K10StockSettings.sideKeyNames[i]).tag(i)
                        }
                    }
                    Picker("Side Key 3 Long (1-14)", selection: $store.stockSettings.sideKey3Long) {
                        ForEach(0..<K10StockSettings.sideKeyNames.count, id: \.self) { i in
                            Text(K10StockSettings.sideKeyNames[i]).tag(i)
                        }
                    }

                    Stepper(L10n.fmt("LCD Red (1-15): %d%%", store.stockSettings.rgbRed), value: $store.stockSettings.rgbRed, in: 0...100, step: 10)
                    Stepper(L10n.fmt("LCD Green (1-16): %d%%", store.stockSettings.rgbGreen), value: $store.stockSettings.rgbGreen, in: 0...100, step: 10)
                    Stepper(L10n.fmt("LCD Blue (1-17): %d%%", store.stockSettings.rgbBlue), value: $store.stockSettings.rgbBlue, in: 0...100, step: 10)
                    Toggle("TX/RX Backlight Color (1-18)", isOn: $store.stockSettings.trxBkColor)
                    Stepper(L10n.fmt("Time Zone (1-19): UTC%+d", store.stockSettings.timeZoneOffset), value: $store.stockSettings.timeZoneOffset, in: -11...12)
                    Picker("Radio Language (1-20)", selection: $store.stockSettings.radioLanguage) {
                        Text("Chinese").tag(0)
                        Text("English").tag(1)
                    }
                }

                // 4. 工作与服务设置 (Manual Menu 2-1 / Menu 3: Work / Menu 4-1)
                Section("Service & Work Settings") {
                    Stepper(L10n.fmt("Squelch (2-1 SQL): %d", store.stockSettings.squelch), value: $store.stockSettings.squelch, in: 0...9)
                    Toggle("VOX (3-1 VOX)", isOn: $store.stockSettings.voxEnable)
                    if store.stockSettings.voxEnable {
                        Stepper(L10n.fmt("VOX Sensitivity: %d", store.stockSettings.voxLevel + 1), value: $store.stockSettings.voxLevel, in: 0...9)
                    }
                    Toggle("Dual Watch (3-2 TDR)", isOn: $store.stockSettings.dualWatch)
                    Stepper(L10n.fmt("DW Lock (3-3): %ds", store.stockSettings.dwLockSec), value: $store.stockSettings.dwLockSec, in: 0...10)
                    Picker("Main Band", selection: $store.stockSettings.mainVfoB) {
                        Text("VFO A").tag(false)
                        Text("VFO B").tag(true)
                    }
                    Toggle("Cross-Band", isOn: $store.stockSettings.crossBand)
                    Stepper(L10n.fmt("TX Timeout (3-4 TOT): %d min", store.stockSettings.txTotMinutes), value: $store.stockSettings.txTotMinutes, in: 0...10)
                    Toggle("Tail Eliminate (3-5 STE)", isOn: $store.stockSettings.tailEliminate)
                    Stepper(L10n.fmt("Repeater Tone (3-6 RP-STE): %d", store.stockSettings.rpSte), value: $store.stockSettings.rpSte, in: 0...10)
                    Toggle("Talk Beep (3-8)", isOn: $store.stockSettings.talkBeep)
                    Picker("Roger Beep (3-9 ROGER)", selection: $store.stockSettings.rogerMode) {
                        ForEach(K10RogerMode.allCases) { m in Text(LocalizedStringKey(m.label)).tag(m) }
                    }
                    Picker("Alarm Mode (3-10 AL-MOD)", selection: $store.stockSettings.alarmMode) {
                        Text("Local").tag(0)
                        Text("Distant").tag(1)
                    }
                    Toggle("Signal Bar (3-11 SBAR)", isOn: $store.stockSettings.sbarEnable)
                    Stepper(L10n.fmt("CW Pitch (3-12): %d Hz", store.stockSettings.cwPitchHz), value: $store.stockSettings.cwPitchHz, in: 400...1500, step: 50)
                    Toggle("Radio+CH Mode (3-13)", isOn: $store.stockSettings.si4732Enable)
                    Toggle("Side Tone (3-15)", isOn: $store.stockSettings.sideTone)
                    Picker("Decode Response (3-16)", selection: $store.stockSettings.decodeRsp) {
                        Text("Off").tag(0)
                        Text("Ring").tag(1)
                        Text("Auto Reply").tag(2)
                        Text("Ring & Auto Reply").tag(3)
                    }
                    Picker("Scan Resume (4-1 SC-REV)", selection: $store.stockSettings.scanResume) {
                        ForEach(K10ScanResumeMode.allCases) { m in Text(LocalizedStringKey(m.label)).tag(m) }
                    }
                }

                // 5. 配件与本机信息 (Manual Menu 10 ACC & Menu 11 HOST INFO)
                Section("Accessories & Host Info") {
                    Toggle("GNSS Positioning (10-1)", isOn: $store.stockSettings.gpsEnable)
                    Toggle("Bluetooth (10-3 BT)", isOn: $store.stockSettings.bleEnable)
                    HStack {
                        Text("Host Name (11-1)")
                        Spacer()
                        TextField("UV-K10Pro-179", text: $store.stockSettings.bleName)
                            .autocorrectionDisabled()
                            .multilineTextAlignment(.trailing)
                            .font(.caption.monospaced())
                    }
                    HStack {
                        Text("Boot Logo (11-2 LOGO1)")
                        Spacer()
                        TextField("UV-K10 Pro", text: $store.stockSettings.welcomeText)
                            .multilineTextAlignment(.trailing)
                    }
                }

                // 6. 原厂完整 APRS 设置 (Manual Menu 9: APRS, 0x01E000)
                Section("APRS Settings (Menu 9)") {
                    Toggle("Enable APRS", isOn: $store.aprsConfig.enabled)
                    Stepper(L10n.fmt("Min TX Interval (9-1): %ds", store.aprsConfig.posInterSec), value: $store.aprsConfig.posInterSec, in: 0...60)
                    Stepper(store.aprsConfig.beaconIntervalSec == 0 ? "Auto Beacon (9-2): Off" : L10n.fmt("Auto Beacon (9-2): %ds", store.aprsConfig.beaconIntervalSec),
                            value: $store.aprsConfig.beaconIntervalSec, in: 0...7200, step: 60)
                    Picker("Format (9-3)", selection: $store.aprsConfig.beaconFormat) {
                        ForEach(K10AprsBeaconFormat.allCases) { f in Text(LocalizedStringKey(f.label)).tag(f) }
                    }
                    Picker("Position Source (9-4)", selection: $store.aprsConfig.posSource) {
                        ForEach(K10AprsPosSource.allCases) { src in Text(LocalizedStringKey(src.label)).tag(src) }
                    }
                    Toggle("APRS Side Tone (9-5)", isOn: $store.aprsConfig.sideTone)
                    Toggle("SMS ACK ID (9-6)", isOn: $store.aprsConfig.smsAckId)
                    Toggle("SMS Auto Reply (9-7)", isOn: $store.aprsConfig.smsAutoReply)
                    Stepper(L10n.fmt("SMS Reply Delay (9-8): %ds", store.aprsConfig.smsReplyDelaySec), value: $store.aprsConfig.smsReplyDelaySec, in: 0...60)
                    Picker("Fixed CH Bandwidth (9-9)", selection: $store.aprsConfig.fixedChBandwidth) {
                        ForEach(K10Bandwidth.allCases) { b in Text(LocalizedStringKey(b.label)).tag(b) }
                    }
                    Picker("Fixed CH TX Power (9-11)", selection: $store.aprsConfig.fixedChTxPower) {
                        ForEach(K10TxPower.allCases) { p in Text(p.label).tag(p) }
                    }
                    Stepper(L10n.fmt("Pre-Carrier Time (9-12): %dms", store.aprsConfig.preTimeMs), value: $store.aprsConfig.preTimeMs, in: 30...990, step: 10)
                    HStack {
                        Text("Local Callsign (9-13)")
                        Spacer()
                        TextField("NOCALL", text: $store.aprsConfig.callsign)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .multilineTextAlignment(.trailing)
                            .font(.body.monospaced())
                    }
                    Stepper(L10n.fmt("Local SSID (9-14): -%d", store.aprsConfig.ssid), value: $store.aprsConfig.ssid, in: 0...15)
                    HStack {
                        Text("ToCall Callsign (9-15)")
                        Spacer()
                        TextField("APRS", text: $store.aprsConfig.tocallCallsign)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .multilineTextAlignment(.trailing)
                            .font(.body.monospaced())
                    }
                    Stepper(L10n.fmt("ToCall SSID (9-16): -%d", store.aprsConfig.tocallSsid), value: $store.aprsConfig.tocallSsid, in: 0...15)
                    HStack {
                        Text("Signal Path (9-17)")
                        Spacer()
                        TextField("WIDE1-1,WIDE2-1", text: $store.aprsConfig.path)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .multilineTextAlignment(.trailing)
                            .font(.caption.monospaced())
                    }
                    LabeledContent("Fixed Pos (9-19)", value: String(format: "%.5f, %.5f (%dm)", store.aprsConfig.fixedLat, store.aprsConfig.fixedLon, store.aprsConfig.fixedAlt))
                        .font(.caption.monospacedDigit())
                    Button {
                        if let c = store.location.coordinate {
                            store.aprsConfig.fixedLat = c.latitude
                            store.aprsConfig.fixedLon = c.longitude
                            store.aprsConfig.fixedAlt = max(0, Int(store.location.altitudeMeters.rounded()))
                            store.saveOfflineSettings()
                        }
                    } label: {
                        Label("填入当前手机坐标", systemImage: "location.fill")
                    }
                    .disabled(store.location.coordinate == nil)
                    HStack {
                        Text("Auto Reply / Comment (9-29)")
                        Spacer()
                        TextField("UV-K10 Pro", text: $store.aprsConfig.comment)
                            .multilineTextAlignment(.trailing)
                    }

                    DisclosureGroup("RX Filter (9-28)") {
                        ForEach(Self.aprsFilterLabels, id: \.bit) { item in
                            Toggle(LocalizedStringKey(item.name), isOn: Binding(
                                get: { (store.aprsConfig.rxFilterMask & (1 << item.bit)) != 0 },
                                set: { on in
                                    if on { store.aprsConfig.rxFilterMask |= (1 << item.bit) }
                                    else { store.aprsConfig.rxFilterMask &= ~(1 << item.bit) }
                                }
                            ))
                        }
                    }
                }

                // 7. 校准文件备份 & 整片 2 MB 外置 Flash 备份（严格只读）
                Section {
                    // 校准扇区 4 KiB
                    HStack(spacing: 10) {
                        Button {
                            Task { await store.backupCalibrationSector() }
                        } label: {
                            Label("读取校准区 (4 KB)", systemImage: "shield.checkered")
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .frame(maxWidth: .infinity, minHeight: 28)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.roundedRectangle(radius: 10))
                        .disabled(!store.ble.state.isConnected || store.isBusy)

                        Button {
                            if let doc = store.makeCalibrationDocument() {
                                exportDoc = doc
                                exportFilename = "k10_calibration_0x020000_\(K10BackupCodec.dateStamp()).bin"
                                exportContentType = .data
                                showExporter = true
                            }
                        } label: {
                            Label("导出校准 .bin", systemImage: "square.and.arrow.up")
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .frame(maxWidth: .infinity, minHeight: 28)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.roundedRectangle(radius: 10))
                        .disabled(store.calibrationBackup == nil)
                    }
                    if !store.calibrationSha256.isEmpty {
                        Text(L10n.fmt("校准 SHA-256：%@…", String(store.calibrationSha256.prefix(24))))
                            .font(.caption2.monospaced())
                            .foregroundStyle(.green)
                    }

                    // 整片 PY25Q16 2 MB 备份 (0x000000..0x1FEFFF)
                    HStack(spacing: 10) {
                        if store.activeTransferTask != nil {
                            Button(role: .destructive) {
                                store.cancelActiveTransfer()
                            } label: {
                                Label("取消整片备份", systemImage: "xmark.circle.fill")
                                    .font(.caption.weight(.medium))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                        } else {
                            Button {
                                store.startFullFlashBackup()
                            } label: {
                                Label("整片备份 (2 MB)", systemImage: "externaldrive.badge.timemachine")
                                    .font(.caption.weight(.medium))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .disabled(!store.ble.state.isConnected || store.isBusy)
                        }

                        Button {
                            if let full = store.fullFlashBackup {
                                exportDoc = BinaryBackupDocument(data: full)
                                exportFilename = "k10_extflash_000000_1FF000_\(K10BackupCodec.dateStamp()).bin"
                                exportContentType = .data
                                showExporter = true
                            }
                        } label: {
                            Label("导出整片 .bin", systemImage: "square.and.arrow.up")
                                .font(.caption.weight(.medium))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(store.fullFlashBackup == nil)
                    }

                    if !store.fullFlashStatusText.isEmpty {
                        Text(store.fullFlashStatusText)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("校准与整片备份（只读）")
                } footer: {
                    Text("仅执行只读备份，不会写入校准区或受保护的设备信息区。")
                }

                // 8. 通信日志
                Section("诊断") {
                    HStack(spacing: 10) {
                        Button {
                            let text = store.logs.joined(separator: "\n")
                            exportDoc = BinaryBackupDocument(data: Data(text.utf8))
                            exportFilename = "k10_comm_log_\(K10BackupCodec.dateStamp()).txt"
                            exportContentType = .plainText
                            showExporter = true
                        } label: {
                            Label("导出日志", systemImage: "square.and.arrow.up")
                                .font(.caption.weight(.medium))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(store.logs.isEmpty)

                        Button {
                            UIPasteboard.general.string = store.logs.joined(separator: "\n")
                            store.statusBanner = L10n.tr("通信日志已复制到剪贴板")
                        } label: {
                            Label("复制日志", systemImage: "doc.on.doc")
                                .font(.caption.weight(.medium))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(store.logs.isEmpty)

                        Button(role: .destructive) {
                            store.logs.removeAll()
                        } label: {
                            Label("清空", systemImage: "trash")
                                .font(.caption.weight(.medium))
                        }
                        .buttonStyle(.bordered)
                        .disabled(store.logs.isEmpty)
                    }

                    DisclosureGroup(L10n.fmt("通信日志 (%d)", store.logs.count), isExpanded: $showLogs) {
                        if store.logs.isEmpty {
                            Text("暂无日志").font(.caption).foregroundStyle(.secondary)
                        } else {
                            ForEach(store.logs.suffix(50).reversed(), id: \.self) { line in
                                Text(line)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
            }
            .navigationTitle("电台设置")
            .navigationBarTitleDisplayMode(.inline)
            .fileExporter(
                isPresented: $showExporter,
                document: exportDoc,
                contentType: exportContentType,
                defaultFilename: exportFilename
            ) { result in
                if case .success(let url) = result {
                    store.statusBanner = L10n.fmt("已保存：%@", url.lastPathComponent)
                    store.appendLog("Backup exported to \(url.lastPathComponent)")
                }
            }
            .fileImporter(
                isPresented: $showSettingsImporter,
                allowedContentTypes: [.json, .data],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    Task { await store.importSettingsFile(url: url, uploadImmediately: importSettingsAndUpload) }
                }
            }
        }
    }
}
