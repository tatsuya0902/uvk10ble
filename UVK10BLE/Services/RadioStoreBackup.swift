import Foundation

/// 频道备份、离线改写、直接上传文件、设置备份、校准文件备份与整片 2MB Flash 备份扩展
extension RadioStore {
    static let fullFlashReadableSize = 0x1FF000 // PY25Q16 2 MB 中原厂 0x02C3 可读范围 (2,093,056 B)

    private var offlineChannelsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("k10_channels_offline.bin")
    }

    private var offlineSettingsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("k10_settings_offline.json")
    }

    // MARK: - 离线本地缓存（无蓝牙时可随时改写并保留）

    func saveOfflineChannels() {
        let bin = K10BackupCodec.encodeChannelsBinary(channels)
        try? bin.write(to: offlineChannelsURL)
    }

    func loadOfflineChannels() {
        guard let data = try? Data(contentsOf: offlineChannelsURL), !data.isEmpty else { return }
        channels = K10BackupCodec.decodeChannelsBinary(data)
    }

    func saveOfflineSettings() {
        let bundle = K10SettingsBackupBundle(
            version: 1,
            exportedAt: Date(),
            firmwareVersion: ble.firmwareVersion.isEmpty ? "K10 Stock" : ble.firmwareVersion,
            stockSettings: stockSettings,
            aprsConfig: aprsConfig
        )
        if let data = try? JSONEncoder().encode(bundle) {
            try? data.write(to: offlineSettingsURL)
        }
    }

    func loadOfflineSettings() {
        guard let data = try? Data(contentsOf: offlineSettingsURL),
              let bundle = try? JSONDecoder().decode(K10SettingsBackupBundle.self, from: data) else { return }
        stockSettings = bundle.stockSettings
        aprsConfig = bundle.aprsConfig
    }

    // MARK: - 频道备份 / 导入离线改写 / 直接上传文件

    func makeChannelsBinaryDocument() -> BinaryBackupDocument {
        BinaryBackupDocument(data: K10BackupCodec.encodeChannelsBinary(channels))
    }

    func makeChannelsCSVDocument() -> BinaryBackupDocument {
        BinaryBackupDocument(data: K10BackupCodec.encodeChannelsCSV(channels))
    }

    func importChannelsFile(url: URL, uploadImmediately: Bool) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        do {
            let data = try Data(contentsOf: url)
            let ext = url.pathExtension.lowercased()
            let parsed: [K10Channel]
            if ext == "csv" || ext == "txt" {
                parsed = K10BackupCodec.decodeChannelsCSV(data)
            } else {
                guard data.count >= K10MemoryMap.channelRecordSize,
                      data.count <= K10MemoryMap.maxChannels * K10MemoryMap.channelRecordSize else {
                    statusBanner = L10n.tr("无效的频道 .bin 文件（大小需为 64 B ~ 64 KiB）")
                    return
                }
                parsed = K10BackupCodec.decodeChannelsBinary(data)
            }

            guard !parsed.isEmpty else {
                statusBanner = L10n.tr("文件中未解析到有效频道记录")
                return
            }

            channels = parsed
            saveOfflineChannels()
            let active = parsed.filter { !$0.isEmpty }.count
            appendLog("Imported channels \(url.lastPathComponent): \(active) active")

            if uploadImmediately {
                guard ble.state.isConnected else {
                    statusBanner = L10n.fmt("已加载 %d 个频道到本地（请先连接蓝牙再写入电台）", active)
                    return
                }
                await writeAllChannels()
            } else {
                statusBanner = L10n.fmt("已离线加载 %d 个频道，可编辑后再写入电台", active)
            }
        } catch {
            statusBanner = L10n.fmt("导入频道文件失败：%@", error.localizedDescription)
        }
    }

    // MARK: - 设置备份 / 导入离线改写 / 直接上传文件

    func makeSettingsBackupDocument() -> BinaryBackupDocument {
        let bundle = K10SettingsBackupBundle(
            version: 1,
            exportedAt: Date(),
            firmwareVersion: ble.firmwareVersion.isEmpty ? "K10 Stock" : ble.firmwareVersion,
            stockSettings: stockSettings,
            aprsConfig: aprsConfig
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = (try? encoder.encode(bundle)) ?? Data()
        return BinaryBackupDocument(data: data)
    }

    func importSettingsFile(url: URL, uploadImmediately: Bool) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        do {
            let data = try Data(contentsOf: url)
            if let bundle = try? JSONDecoder().decode(K10SettingsBackupBundle.self, from: data) {
                stockSettings = bundle.stockSettings
                aprsConfig = bundle.aprsConfig
                appendLog("Imported settings bundle: \(url.lastPathComponent)")
            } else if data.count == K10MemoryMap.settingsSize {
                stockSettings = K10StockSettings.decode(data)
                appendLog("Imported 0x013000 settings .bin")
            } else if data.count == K10MemoryMap.aprsConfigSize {
                aprsConfig = K10AprsConfig.decode(data)
                appendLog("Imported 0x01E000 APRS config .bin")
            } else {
                statusBanner = L10n.tr("无法识别的设置文件格式")
                return
            }

            saveOfflineSettings()
            if uploadImmediately {
                guard ble.state.isConnected else {
                    statusBanner = L10n.tr("设置已离线载入（连接蓝牙后点击“写入电台”生效）")
                    return
                }
                await writeRadioSettings()
            } else {
                statusBanner = L10n.tr("设置已离线载入，可修改后再写入电台")
            }
        } catch {
            statusBanner = L10n.fmt("导入设置失败：%@", error.localizedDescription)
        }
    }

    // MARK: - 校准文件备份 (0x020000, 4 KiB 严格只读)

    func makeCalibrationDocument() -> BinaryBackupDocument? {
        guard let cal = calibrationBackup else { return nil }
        return BinaryBackupDocument(data: cal)
    }

    // MARK: - 整片外置 Flash 备份 (PY25Q16 2 MB: 0x000000–0x1FEFFF, 只读, 支持取消)

    func startFullFlashBackup() {
        guard ble.state.isConnected else {
            statusBanner = L10n.tr("请先连接 UV-K10 Pro 蓝牙")
            return
        }
        activeTransferTask?.cancel()
        activeTransferTask = Task { [weak self] in
            await self?.runFullFlashBackup()
        }
    }

    func cancelActiveTransfer() {
        activeTransferTask?.cancel()
        activeTransferTask = nil
        isBusy = false
        fullFlashStatusText = L10n.tr("已取消整片备份")
        statusBanner = L10n.tr("已中止当前备份任务")
    }

    private func runFullFlashBackup() async {
        let total = Self.fullFlashReadableSize // 2,093,056 B
        isBusy = true
        progress = 0
        fullFlashStatusText = L10n.tr("正在读取整片备份 (0 / 2044 KiB)…")
        statusBanner = L10n.tr("开始整片 2 MB 备份（预计约 30 分钟，可随时取消）")
        let startTime = Date()
        defer {
            isBusy = false
            activeTransferTask = nil
        }

        var output = Data(capacity: total)
        let blockSize = 4096 // 每 4 KiB 更新一次进度与速率
        var addr: UInt32 = 0

        do {
            while Int(addr) < total {
                try Task.checkCancellation()
                let chunkLen = min(blockSize, total - Int(addr))
                let block = try await ble.readFlash(address: addr, length: chunkLen)
                output.append(block)
                addr += UInt32(chunkLen)

                let done = Double(addr)
                progress = done / Double(total)
                let elapsed = max(0.1, Date().timeIntervalSince(startTime))
                let bps = done / elapsed
                let etaSec = Int((Double(total) - done) / max(1.0, bps))
                fullFlashStatusText = L10n.fmt(
                    "%d / %d KiB · %.2f KB/s · 预计剩余 %dm%02ds",
                    Int(addr) / 1024, total / 1024, bps / 1024.0, etaSec / 60, etaSec % 60
                )
            }

            fullFlashBackup = output
            fullFlashSha256 = K10BackupCodec.sha256Hex(output)
            fullFlashStatusText = L10n.fmt("整片备份完成 (%d B · SHA-256 %@…)", output.count, String(fullFlashSha256.prefix(12)))
            statusBanner = L10n.tr("整片 2 MB 备份就绪，请点击“导出整片 .bin”保存")
            appendLog("Full flash backup complete: \(output.count) B, SHA-256=\(fullFlashSha256)")
        } catch is CancellationError {
            fullFlashStatusText = L10n.fmt("已取消整片备份（已完成 %d KiB）", Int(addr) / 1024)
        } catch {
            fullFlashStatusText = L10n.fmt("整片备份中断：%@", error.localizedDescription)
            statusBanner = fullFlashStatusText
            appendLog("Full flash backup failed: \(error.localizedDescription)")
        }
    }
}
