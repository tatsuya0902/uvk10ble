import SwiftUI
import UniformTypeIdentifiers

/// 频道设置页（独立写频标签）：支持 BLE 读写、频道备份导出（.bin/.csv）、离线改写与直接上传文件到电台
struct ChannelsTabView: View {
    @EnvironmentObject var store: RadioStore
    @State private var searchText: String = ""
    @State private var showEmptySlots: Bool = false
    @State private var editingChannel: K10Channel?

    // 文件导入/导出状态
    @State private var showExporter: Bool = false
    @State private var exportDoc: BinaryBackupDocument = BinaryBackupDocument()
    @State private var exportFilename: String = "k10_channels.bin"
    @State private var exportContentType: UTType = .data
    @State private var showImporter: Bool = false
    @State private var importAndUploadImmediately: Bool = false

    private var displayedChannels: [K10Channel] {
        store.channels.filter { ch in
            if !showEmptySlots && ch.isEmpty { return false }
            if searchText.isEmpty { return true }
            let q = searchText.lowercased()
            return ch.name.lowercased().contains(q)
                || ch.formattedRxFreq.lowercased().contains(q)
                || String(ch.index + 1).contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if store.isBusy {
                    VStack(spacing: 4) {
                        ProgressView(value: store.progress)
                        Text(store.statusBanner ?? L10n.tr("正在通信…"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial)
                }

                List {
                    // 1. 联机读写与离线状态提示
                    Section {
                        if !store.ble.state.isConnected {
                            Label("离线编辑模式：所有修改自动保存在本地，连接蓝牙后可一键写入电台。", systemImage: "internaldrive")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }

                        HStack(spacing: 10) {
                            Button {
                                Task { await store.readChannels() }
                            } label: {
                                Label("从电台读取", systemImage: "arrow.down.circle.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .disabled(!store.ble.state.isConnected || store.isBusy)

                            Button {
                                Task { await store.writeAllChannels() }
                            } label: {
                                Label("写入电台", systemImage: "arrow.up.circle.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .disabled(!store.ble.state.isConnected || store.isBusy || store.channels.isEmpty)
                        }

                        Picker("读取范围", selection: $store.channelScanLimit) {
                            Text("前 64 槽").tag(64)
                            Text("前 128 槽").tag(128)
                            Text("前 256 槽").tag(256)
                            Text("全部 1024 槽").tag(1024)
                        }
                        Toggle("显示空白信道槽", isOn: $showEmptySlots)
                    } header: {
                        Text("写频操作")
                    }

                    // 2. 频道备份、离线导入改写与直接上传文件
                    Section("频道备份与文件直传") {
                        HStack(spacing: 10) {
                            Button {
                                exportDoc = store.makeChannelsBinaryDocument()
                                exportFilename = "k10_channels_0x000000_\(K10BackupCodec.dateStamp()).bin"
                                exportContentType = .data
                                showExporter = true
                            } label: {
                                Label("备份 .bin", systemImage: "square.and.arrow.up")
                                    .font(.caption.weight(.medium))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .disabled(store.channels.isEmpty)

                            Button {
                                exportDoc = store.makeChannelsCSVDocument()
                                exportFilename = "k10_channels_\(K10BackupCodec.dateStamp()).csv"
                                exportContentType = .plainText
                                showExporter = true
                            } label: {
                                Label("导出 CSV", systemImage: "tablecells")
                                    .font(.caption.weight(.medium))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .disabled(store.channels.isEmpty)
                        }

                        HStack(spacing: 10) {
                            Button {
                                importAndUploadImmediately = false
                                showImporter = true
                            } label: {
                                Label("导入离线改写", systemImage: "doc.badge.gearshape")
                                    .font(.caption.weight(.medium))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)

                            Button {
                                importAndUploadImmediately = true
                                showImporter = true
                            } label: {
                                Label("导入并写入电台", systemImage: "arrow.up.doc.fill")
                                    .font(.caption.weight(.medium))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .disabled(!store.ble.state.isConnected || store.isBusy)
                        }
                    }

                    // 3. 信道列表
                    Section(L10n.fmt("信道列表 (%d)", displayedChannels.count)) {
                        if displayedChannels.isEmpty {
                            VStack(spacing: 6) {
                                Text(store.channels.isEmpty ? "尚未读取或导入频道" : "无匹配频道")
                                    .foregroundStyle(.secondary)
                                if store.channels.isEmpty {
                                    Text("可连接电台读取、导入本地 .bin/.csv 备份，或点右上角“+”直接离线新建频道。")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                        .multilineTextAlignment(.center)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 20)
                        } else {
                            ForEach(displayedChannels) { ch in
                                Button {
                                    editingChannel = ch
                                } label: {
                                    HStack {
                                        Text(String(format: "%03d", ch.index + 1))
                                            .font(.caption.bold().monospacedDigit())
                                            .foregroundStyle(.secondary)
                                            .frame(width: 32, alignment: .leading)

                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 6) {
                                                Text(ch.name.isEmpty ? "CH-\(ch.index + 1)" : ch.name)
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundStyle(.primary)
                                                if !ch.isEmpty {
                                                    Text(LocalizedStringKey(ch.txPower.label))
                                                        .font(.caption2)
                                                        .padding(.horizontal, 4)
                                                        .padding(.vertical, 1)
                                                        .background(Color.blue.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
                                                }
                                            }
                                            Text(ch.formattedRxFreq)
                                                .font(.caption.monospacedDigit())
                                                .foregroundStyle(ch.isEmpty ? .tertiary : .secondary)
                                        }

                                        Spacer()

                                        if !ch.isEmpty {
                                            VStack(alignment: .trailing, spacing: 2) {
                                                Text(ch.formattedTone)
                                                    .font(.caption2.monospacedDigit())
                                                    .foregroundStyle(.secondary)
                                                Text("\(ch.modulation.label) · \(ch.bandwidth == .wide ? "25k" : "12.5k")")
                                                    .font(.caption2)
                                                    .foregroundStyle(.tertiary)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .searchable(text: $searchText, prompt: "搜索频道名或频率")
            .navigationTitle("频道写频")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        let nextIdx = store.channels.first(where: { $0.isEmpty })?.index ?? store.channels.count
                        editingChannel = K10Channel.empty(index: min(nextIdx, K10MemoryMap.maxChannels - 1))
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(item: $editingChannel) { ch in
                ChannelEditorSheet(channel: ch) { updated in
                    store.saveChannelLocally(updated)
                }
            }
            .fileExporter(
                isPresented: $showExporter,
                document: exportDoc,
                contentType: exportContentType,
                defaultFilename: exportFilename
            ) { result in
                if case .success(let url) = result {
                    store.statusBanner = L10n.fmt("已导出：%@", url.lastPathComponent)
                    store.appendLog("Channels backup exported to \(url.lastPathComponent)")
                }
            }
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes: [.data, .commaSeparatedText, .plainText],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    Task { await store.importChannelsFile(url: url, uploadImmediately: importAndUploadImmediately) }
                }
            }
        }
    }
}

struct ChannelEditorSheet: View {
    @State private var ch: K10Channel
    @State private var rxText: String
    @State private var offText: String
    @State private var rxToneText: String
    @State private var txToneText: String
    @Environment(\.dismiss) private var dismiss
    let onSave: (K10Channel) -> Void

    init(channel: K10Channel, onSave: @escaping (K10Channel) -> Void) {
        _ch = State(initialValue: channel)
        _rxText = State(initialValue: channel.isEmpty ? "438.50000" : String(format: "%.5f", channel.rxFreqMHz))
        _offText = State(initialValue: String(format: "%.5f", channel.txOffsetMHz))
        _rxToneText = State(initialValue: channel.rxCtcssTenths > 0 ? String(format: "%.1f", Double(channel.rxCtcssTenths) / 10.0) : "")
        _txToneText = State(initialValue: channel.txCtcssTenths > 0 ? String(format: "%.1f", Double(channel.txCtcssTenths) / 10.0) : "")
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    LabeledContent("信道号", value: String(format: "CH-%03d", ch.index + 1))
                    TextField("频道名称 (最多16字符)", text: $ch.name)
                        .autocorrectionDisabled()
                }

                Section("频率与差频 (MHz)") {
                    HStack {
                        Text("接收频率")
                        Spacer()
                        TextField("438.50000", text: $rxText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .font(.body.monospacedDigit())
                    }
                    Picker("差频方向", selection: $ch.offsetDir) {
                        ForEach(K10OffsetDirection.allCases) { d in
                            Text(LocalizedStringKey(d.label)).tag(d)
                        }
                    }
                    if ch.offsetDir != .none {
                        HStack {
                            Text("频差 (MHz)")
                            Spacer()
                            TextField("5.00000", text: $offText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .font(.body.monospacedDigit())
                        }
                    }
                }

                Section("亚音与射频参数") {
                    HStack {
                        Text("接收 CTCSS (Hz)")
                        Spacer()
                        TextField("留空为无", text: $rxToneText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    HStack {
                        Text("发射 CTCSS (Hz)")
                        Spacer()
                        TextField("留空为无", text: $txToneText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    Picker("发射功率", selection: $ch.txPower) {
                        ForEach(K10TxPower.allCases) { p in Text(LocalizedStringKey(p.label)).tag(p) }
                    }
                    Picker("带宽", selection: $ch.bandwidth) {
                        ForEach(K10Bandwidth.allCases) { b in Text(LocalizedStringKey(b.label)).tag(b) }
                    }
                    Picker("调制方式", selection: $ch.modulation) {
                        ForEach(K10Modulation.allCases) { m in Text(LocalizedStringKey(m.label)).tag(m) }
                    }
                }

                Section {
                    Button("清空该信道槽", role: .destructive) {
                        var cleared = ch
                        cleared.rxFreq10Hz = 0
                        cleared.name = ""
                        onSave(cleared)
                        dismiss()
                    }
                }
            }
            .navigationTitle(L10n.fmt("编辑 CH-%d", ch.index + 1))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") {
                        var updated = ch
                        if let rx = Double(rxText) { updated.rxFreqMHz = rx }
                        if let off = Double(offText) { updated.txOffsetMHz = off }
                        updated.rxCtcssTenths = UInt16(max(0, ((Double(rxToneText) ?? 0) * 10.0).rounded()))
                        updated.txCtcssTenths = UInt16(max(0, ((Double(txToneText) ?? 0) * 10.0).rounded()))
                        onSave(updated)
                        dismiss()
                    }
                    .bold()
                }
            }
        }
    }
}
