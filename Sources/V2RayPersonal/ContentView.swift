import SwiftUI

private enum Palette {
    static let mint = Color(red: 0.28, green: 0.79, blue: 0.66)
    static let blue = Color(red: 0.33, green: 0.61, blue: 0.91)
    static func background(_ dark: Bool) -> Color { dark ? Color(red: 0.045, green: 0.075, blue: 0.095) : Color(red: 0.94, green: 0.97, blue: 0.96) }
    static func surface(_ dark: Bool) -> Color { dark ? Color(red: 0.075, green: 0.12, blue: 0.145) : .white }
}

struct ContentView: View {
    @StateObject private var engine = ProxyController()
    @StateObject private var store = AppModel()
    @StateObject private var energy = EnergyState()
    @State private var checkingUpdate = false
    @State private var launchDate: Date?
    @State private var tab = 0
    @State private var showImport = false
    @Environment(\.colorScheme) private var scheme
    private var dark: Bool { (store.colorScheme ?? scheme) == .dark }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                Group {
                    if tab == 0 { home }
                    else if tab == 1 { configs }
                    else { settings }
                }
                .frame(maxWidth: 820)
                .padding(.horizontal, 32).padding(.top, 20).padding(.bottom, 28)
                .frame(maxWidth: .infinity)
            }.id(tab)
            navigation
        }
        .background(SpaceBackdrop())
        .background(SwipeReader { direction in
            guard !showImport else { return }
            let step = store.language == "fa" ? -direction : direction
            tab = min(2, max(0, tab + step))
        })
        .fontDesign(.rounded)
        .tint(Palette.mint)
        .preferredColorScheme(store.colorScheme)
        .environment(\.layoutDirection, store.language == "fa" ? .rightToLeft : .leftToRight)
        .onAppear { store.load(); energy.refresh(); engine.updateEnergy(energy.policy, metricsVisible: tab == 0) }
        .onChange(of: energy.policy) { _, policy in
            engine.updateEnergy(policy, metricsVisible: tab == 0)
            if !policy.visible || policy.sleeping { store.stopOptionalWork() }
            store.probeConcurrency = policy.probeConcurrency
        }
        .onChange(of: tab) { _, value in engine.updateEnergy(energy.policy, metricsVisible: value == 0) }
        .onChange(of: engine.busy) { wasBusy, busy in
            if wasBusy && !busy { Task { await store.handleCoreStopped() } }
        }
        .sheet(isPresented: $showImport) { ImportSheet(store: store, engine: engine) }
        .alert(L("اطلاع", "Notice"), isPresented: Binding(get: { store.notice != nil }, set: { if !$0 { store.notice = nil } })) {
            Button(L("باشه", "OK")) { store.notice = nil }
        } message: { Text(store.notice ?? "") }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkles").font(.system(size: 28, weight: .light)).foregroundStyle(Palette.mint)
            VStack(alignment: .leading, spacing: 3) {
                Text("Armonix").font(.system(size: 24, weight: .black, design: .rounded)).tracking(1.5)
                Text(L("جهان شخصی تو", "Your personal universe")).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            HStack(spacing: 7) {
                Circle().fill(engine.internetReady ? Palette.mint : engine.busy ? .orange : .secondary.opacity(0.5)).frame(width: 7, height: 7)
                Text(status).font(.caption.weight(.medium))
            }
            .padding(.horizontal, 13).padding(.vertical, 9)
            .background(Palette.surface(dark), in: Capsule())
        }
        .padding(.horizontal, 32).padding(.top, 23).padding(.bottom, 14)
    }

    private var currentProfile: ServerProfile? { engine.busy ? store.runningProfile ?? store.selected : store.selected }
    private var status: String {
        if store.proxyBusy { return L("تنظیم شبکه…", "Configuring network…") }
        if engine.checkingInternet { return L("بررسی اینترنت…", "Checking internet…") }
        if store.tunnelActive { return L("متصل • تونل TUN", "Connected • TUN") }
        if store.connectionMode == "tun" && engine.internetReady { return L("هسته آماده؛ تونل فعال نیست", "Core ready; TUN not active") }
        if engine.internetReady { return store.systemProxyActive ? L("متصل • پراکسی سیستم", "Connected • system proxy") : L("متصل • پراکسی محلی", "Connected • local proxy") }
        if engine.ready { return L("هسته روشن؛ اینترنت تأیید نشده", "Core ready; internet unverified") }
        return engine.busy ? L("در حال راه‌اندازی", "Starting") : L("آمادهٔ پرتاب", "Ready to launch")
    }
    private var home: some View {
        VStack(spacing: 12) {
            VStack(spacing: 7) {
                Text(engine.internetReady ? L("به مدار رسیدی.", "You’re in orbit.") : L("آمادهٔ اوج گرفتن؟", "Ready to rise?"))
                    .font(.system(size: 33, weight: .semibold, design: .rounded))
                Text(engine.internetReady ? L("مسیر اینترنت بررسی شد. حالا آرام و سبک ادامه بده.", "Internet route verified. Keep moving, effortlessly.") : L("یک مسیر انتخاب کن؛ ما رو به بالا حرکت می‌کنیم.", "Choose a route. We’ll take it from here."))
                    .font(.callout).foregroundStyle(.secondary)
            }
            SpaceScene(active: engine.busy || store.connecting, connected: engine.internetReady, reduceMotion: store.reducedMotion, flightStart: launchDate, frameInterval: energy.policy.frameInterval, paused: !energy.policy.animate)
                .frame(height: 330)
            Button {
                Task {
                    if engine.busy { await store.disconnect(engine) }
                    else if store.selected == nil { tab = 1; showImport = true }
                    else { launchDate = Date(); await store.connect(engine) }
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: engine.busy ? "stop.fill" : "power")
                    Text(engine.busy ? L("بازگشت به زمین", "Disconnect") : L("شروع صعود", "Launch"))
                }
                .font(.headline).frame(width: 220, height: 52)
                .foregroundStyle(Color(red: 0.04, green: 0.12, blue: 0.13))
                .background(engine.busy ? Palette.blue : Palette.mint, in: Capsule())
            }
            .buttonStyle(.plain).disabled(store.testing || store.proxyBusy || store.connecting)
            .accessibilityLabel(engine.busy ? L("قطع اتصال", "Disconnect") : L("شروع اتصال", "Connect"))
            if engine.busy, let time = engine.connectedAt {
                Text(time, style: .timer).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
            }
            Button { tab = 1 } label: {
                HStack(spacing: 14) {
                    Text(currentProfile?.flag ?? "🌐").font(.system(size: 29))
                        .frame(width: 44, height: 44).background(Palette.mint.opacity(0.1), in: RoundedRectangle(cornerRadius: 13))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(L("سرور انتخاب‌شده", "SELECTED SERVER")).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                        Text(currentProfile?.name ?? L("یک کانفیگ اضافه کن", "Add your first configuration")).font(.headline).lineLimit(1)
                    }
                    Spacer()
                    Text(currentProfile?.countryName ?? "—").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    Image(systemName: "chevron.forward").font(.caption)
                }.panel(dark: dark)
            }.buttonStyle(.plain)
            HStack(spacing: 14) {
                trafficCard(title: L("دانلود", "Download"), symbol: "arrow.down", rate: engine.downloadRate, total: engine.downloaded, color: Palette.mint)
                trafficCard(title: L("آپلود", "Upload"), symbol: "arrow.up", rate: engine.uploadRate, total: engine.uploaded, color: Palette.blue)
            }
            if engine.networkChanged && store.systemProxyActive {
                Label(L("نوع شبکه عوض شده؛ برای اعمال پراکسی روی شبکهٔ جدید یک‌بار قطع و وصل کنید.", "Network interface changed. Reconnect once to apply system proxy to the new interface."), systemImage: "network")
                    .font(.caption).foregroundStyle(.orange)
            }
            if (store.useSystemProxy || store.connectionMode == "tun") && !engine.busy {
                Text(L("برای وصل‌شدن مرورگرها، macOS ممکن است اجازهٔ مدیر مک را بخواهد.", "macOS may ask for admin permission to connect browsers through the system proxy."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if engine.internetReady && ((store.connectionMode == "tun" && !store.tunnelActive) || (store.connectionMode != "tun" && store.useSystemProxy && !store.systemProxyActive)) {
                Button(store.connectionMode == "tun" ? L("فعال‌کردن تونل TUN", "Activate TUN") : L("فعال‌کردن پراکسی سیستم", "Enable system proxy")) { Task { await store.retryConnection(engine) } }
                    .disabled(store.proxyBusy || store.connecting)
            }
            if let error = engine.internetError {
                VStack(spacing: 10) {
                    Label(error, systemImage: "exclamationmark.circle").font(.callout).foregroundStyle(.orange)
                    Button(L("بررسی دوبارهٔ اتصال", "Retry connection check")) { Task { await store.retryConnection(engine) } }
                        .disabled(engine.checkingInternet)
                }.panel(dark: dark)
            }
            speedPanel
            if !engine.message.isEmpty, !engine.busy, !engine.logs.isEmpty {
                Label(engine.message, systemImage: "info.circle").font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
            Label(store.tunnelActive ? L("تونل TUN برای اینترنت IPv4/IPv6 فعال است؛ شبکهٔ محلی از مسیر معمول می‌رود.", "TUN routes internet IPv4/IPv6; local network routes remain local.") : store.systemProxyActive ? L("پراکسی سیستم برای مرورگرها فعال است؛ VPN سراسری نیست.", "System proxy is active for compatible apps; this is not a full VPN.") : L("حالت محلی • SOCKS5 127.0.0.1:10808", "Local mode • SOCKS5 127.0.0.1:10808"), systemImage: "network")
                .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
        }
    }
    private func trafficCard(title: String, symbol: String, rate: Double, total: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: symbol).font(.callout).foregroundStyle(color)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(engine.statsAvailable ? String(format: "%.2f", rate * 8 / 1_000_000) : "—")
                    .font(.system(size: 32, weight: .medium, design: .rounded)).monospacedDigit().contentTransition(.numericText())
                Text("Mbps").font(.caption).foregroundStyle(.secondary)
            }.environment(\.layoutDirection, .leftToRight)
            Text(L("مصرف این نشست: ", "Session total: ") + (engine.statsAvailable || total > 0 ? ByteCountFormatter.string(fromByteCount: Int64(total), countStyle: .decimal) : "—"))
                .font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading).panel(dark: dark)
    }
    private var speedPanel: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Label(L("آزمون سرعت", "Speed test"), systemImage: "speedometer").font(.headline)
                Spacer()
                Button(store.testing ? store.testStage : L("شروع تست", "Run test")) {
                    store.startSpeedTest(engine)
                }.disabled(!engine.ready || store.testing).buttonStyle(.bordered)
            }
            if store.testing { ProgressView().controlSize(.small) }
            HStack {
                testValue(L("دانلود", "Download"), value: store.testDownload, unit: "Mbps")
                Spacer()
                testValue(L("آپلود", "Upload"), value: store.testUpload, unit: "Mbps")
                Spacer()
                testValue(L("زمان پاسخ HTTPS", "HTTPS response"), value: store.latency, unit: "ms")
            }
            Text(L("آزمون سریع با Cloudflare، حدود ۶ مگابایت مصرف دارد. ابتدا اتصال را شروع کنید.", "Quick Cloudflare test uses about 6 MB. Connect first."))
                .font(.caption).foregroundStyle(.secondary)
            if let date = store.testDate { Text(date, style: .time).font(.caption).foregroundStyle(.secondary) }
        }.panel(dark: dark)
    }
    private func testValue(_ title: String, value: Double?, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value.map { String(format: "%.1f %@", $0, unit) } ?? "—")
                .font(.system(.body, design: .rounded).weight(.medium)).monospacedDigit()
                .environment(\.layoutDirection, .leftToRight)
        }
    }

    private var configs: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                VStack(alignment: .leading, spacing: 7) {
                    Text(L("مسیرهای تو", "Your routes")).font(.largeTitle.weight(.semibold))
                    Text(L("کانفیگ‌ها و اشتراک‌ها، همه در یک جا.", "Configurations and subscriptions, in one place.")).foregroundStyle(.secondary)
                }
                Spacer()
                Button { showImport = true } label: { Label(L("افزودن", "Add"), systemImage: "plus") }
                    .buttonStyle(.borderedProminent).disabled(store.importing)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    groupChip("all", title: L("همهٔ کانفیگ‌ها", "All configs"))
                    groupChip("manual", title: L("دستی", "Manual"))
                    ForEach(store.vault.subscriptions) { subscription in
                        groupChip(subscription.id.uuidString, title: store.subscriptionLabel(subscription))
                    }
                }.padding(.vertical, 4)
            }
            HStack {
                Button {
                    if store.pinging { store.stopPings() } else { store.ping(store.filteredProfiles) }
                } label: { Label(store.pinging ? L("توقف پینگ", "Stop tests") : L("پینگ سرورها", "Ping servers"), systemImage: store.pinging ? "stop.fill" : "waveform.path.ecg") }
                    .buttonStyle(.borderedProminent).disabled(store.filteredProfiles.isEmpty)
                if store.pinging { Text("\(store.pingCompleted) / \(store.pingTotal)").monospacedDigit(); ProgressView().controlSize(.small) }
                Spacer()
                Toggle(L("مرتب‌سازی با پینگ", "Sort by latency"), isOn: $store.sortByLatency).toggleStyle(.switch).controlSize(.small)
            }
            Text(L("پینگ HTTPS از مسیر واقعی هر سرور؛ عدد کمتر یعنی پاسخ سریع‌تر، نه الزاماً دانلود بیشتر.", "HTTPS latency through each server. Lower means faster response, not necessarily higher bandwidth."))
                .font(.caption).foregroundStyle(.secondary)
            if !vaultEmpty && store.filteredProfiles.isEmpty { Text(L("این گروه کانفیگی ندارد.", "No configurations in this group.")).foregroundStyle(.secondary).padding(24) }
            if engine.busy { Label(L("برای تغییر سرور یا اشتراک، اتصال را قطع کن.", "Disconnect before changing servers or subscriptions."), systemImage: "info.circle").font(.caption).foregroundStyle(.secondary) }
            if vaultEmpty {
                VStack(spacing: 16) {
                    Image(systemName: "point.3.connected.trianglepath.dotted").font(.system(size: 44)).foregroundStyle(Palette.mint)
                    Text(L("اولین مسیرت را اضافه کن", "Add your first route")).font(.title3.weight(.medium))
                    Text(L("لینک VLESS، کانفیگ JSON یا لینک اشتراک", "VLESS link, JSON config or subscription URL")).foregroundStyle(.secondary)
                    Button(L("افزودن کانفیگ", "Add configuration")) { showImport = true }.buttonStyle(.bordered)
                }.frame(maxWidth: .infinity).padding(.vertical, 65).panel(dark: dark)
            }
            ForEach(store.filteredProfiles) { profile in
                HStack(spacing: 14) {
                    Button { store.select(profile.id) } label: {
                        HStack(spacing: 14) {
                            Text(profile.flag).font(.system(size: 32))
                                .frame(width: 48, height: 48)
                                .background(Palette.mint.opacity(store.vault.selectedID == profile.id ? 0.16 : 0.04), in: RoundedRectangle(cornerRadius: 15))
                            if store.vault.selectedID == profile.id { Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.mint) }
                            VStack(alignment: .leading, spacing: 6) {
                                Text(profile.name).font(.headline).lineLimit(1)
                                HStack(spacing: 6) {
                                    Text(profile.countryName)
                                    Text("·")
                                    Text(profile.endpoint).lineLimit(1)
                                }.font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(profile.subscriptionID == nil ? L("دستی", "Manual") : L("اشتراک", "Subscription"))
                                .font(.caption).foregroundStyle(.secondary)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(engine.busy)
                    VStack(spacing: 6) {
                        if store.probingIDs.contains(profile.id) { ProgressView().controlSize(.small) }
                        else if let result = store.latencyResults[profile.id] {
                            Text(result.milliseconds.map { String(format: "%.0f ms", $0) } ?? L("ناموفق", "Failed"))
                                .font(.system(.callout, design: .rounded).weight(.medium))
                                .foregroundStyle(result.failed ? Color.orange : Palette.mint)
                        } else { Text("— ms").font(.caption).foregroundStyle(.secondary) }
                        Button(L("پینگ", "Ping")) { store.ping([profile]) }.controlSize(.small).disabled(store.pinging)
                    }.frame(minWidth: 70)
                    Button { store.remove(profile.id) } label: { Image(systemName: "trash").foregroundStyle(.secondary) }
                        .buttonStyle(.plain).disabled(engine.busy || store.importing)
                        .accessibilityLabel(L("حذف کانفیگ", "Delete configuration"))
                }.panel(dark: dark)
            }
            if !store.vault.subscriptions.isEmpty {
                Text(L("اشتراک‌ها", "Subscriptions")).font(.title3.weight(.semibold)).padding(.top, 12)
                ForEach(store.vault.subscriptions) { subscription in
                    HStack(spacing: 14) {
                        Image(systemName: "link").foregroundStyle(Palette.blue)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(store.subscriptionLabel(subscription)).font(.headline)
                            if let date = subscription.updatedAt {
                                Text(L("آخرین به‌روزرسانی: ", "Last updated: ") + date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button {
                            Task {
                                do { try await store.fetchSubscription(name: subscription.name, address: subscription.url, existingID: subscription.id, proxyAvailable: engine.ready) }
                                catch { store.notice = error.localizedDescription }
                            }
                        } label: { Image(systemName: "arrow.clockwise") }.disabled(store.importing)
                        .accessibilityLabel(L("به‌روزرسانی اشتراک", "Refresh subscription"))
                        Button(role: .destructive) { store.removeSubscription(subscription.id) } label: { Image(systemName: "trash") }
                            .disabled(engine.busy || store.importing).accessibilityLabel(L("حذف اشتراک و سرورها", "Delete subscription and its servers"))
                    }.panel(dark: dark)
                }
            }
            Text(L("آیکون هر کانفیگ همان پرچم داخل نام آن است؛ اگر نام پرچم نداشته باشد، آیکون عمومی نمایش داده می‌شود.", "Each config uses the flag in its name as its avatar. Names without a flag use a globe."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
    private var vaultEmpty: Bool { store.vault.profiles.isEmpty }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(L("به سبک خودت", "Make it yours")).font(.largeTitle.weight(.semibold))
            Text(L("آرامش در ظاهر. کنترل در جزئیات.", "A calmer interface. More control underneath.")).foregroundStyle(.secondary)
            VStack(spacing: 18) {
                settingRow(L("زبان", "Language"), symbol: "globe") {
                    Picker("", selection: $store.language) { Text("فارسی").tag("fa"); Text("English").tag("en") }.labelsHidden().frame(width: 170)
                }
                Divider()
                settingRow(L("ظاهر", "Appearance"), symbol: "circle.lefthalf.filled") {
                    Picker("", selection: $store.appearance) {
                        Text(L("سیستم", "System")).tag("system"); Text(L("روز", "Light")).tag("light"); Text(L("شب", "Dark")).tag("dark")
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 230)
                }
                Divider()
                settingRow(L("کاهش حرکت", "Reduce motion"), symbol: "wind") {
                    Toggle("", isOn: $store.reducedMotion).labelsHidden().toggleStyle(.switch)
                }
            }.panel(dark: dark)
            VStack(alignment: .leading, spacing: 15) {
                Picker(L("نوع اتصال", "Connection mode"), selection: $store.connectionMode) {
                    Text(L("پراکسی سیستم", "System proxy")).tag("proxy")
                    Text(L("تونل سراسری TUN · آزمایشی", "Global TUN · experimental")).tag("tun")
                }.pickerStyle(.segmented).disabled(engine.busy || store.proxyBusy || store.connecting)
                if store.connectionMode == "tun" {
                    Text(L("تونل واقعی utun با اجازهٔ مدیر؛ مسیر اینترنت IPv4 و IPv6 و DNS روی شبکهٔ فعال تغییر می‌کند و هنگام قطع بازمی‌گردد. VPNهای دیگر را قطع کنید. این حالت هنوز با دسترسی مدیر روی دستگاه شما تأیید نشده است.", "Real utun with admin authorization; changes IPv4/IPv6 internet routes and active-service DNS, restoring them on disconnect. Disconnect other VPNs first. Privileged operation is not yet validated on this device."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Toggle(L("پراکسی سیستم برای مرورگرها", "System proxy for browsers"), isOn: $store.useSystemProxy)
                    .toggleStyle(.switch).disabled(engine.busy || store.proxyBusy || store.connectionMode == "tun")
                Text(L("پس از بررسی اتصال، SOCKS5 روی شبکهٔ فعال تنظیم می‌شود و هنگام قطع، تنظیم قبلی برمی‌گردد. macOS ممکن است رمز مدیر بخواهد. برنامه‌هایی که پراکسی را رعایت نمی‌کنند از این مسیر عبور نمی‌کنند.", "After connectivity checks, SOCKS5 is applied to the active network and restored on disconnect. macOS may request admin permission. Apps that ignore system proxies are not covered."))
                    .font(.caption).foregroundStyle(.secondary)
                if store.needsProxyRecovery {
                    Button(L("بازگردانی تنظیمات شبکه", "Restore network settings")) {
                        Task { do { try await store.restoreProxy() } catch { store.notice = error.localizedDescription } }
                    }.disabled(store.proxyBusy)
                }
                Divider()
                Toggle(L("اجازهٔ اشتراک HTTP بدون رمزگذاری", "Allow unencrypted HTTP subscriptions"), isOn: $store.allowHTTPSubscription)
                    .toggleStyle(.switch)
                Text(L("فقط برای لینک‌هایی که HTTPS ندارند؛ آدرس و محتوای اشتراک در شبکه رمزگذاری نمی‌شود.", "Only for subscriptions without HTTPS. The URL and contents travel without encryption."))
                    .font(.caption).foregroundStyle(.secondary)
            }.panel(dark: dark)
            VStack(alignment: .leading, spacing: 16) {
                Label("DNS", systemImage: "network").font(.headline)
                Picker(L("سرویس DNS", "DNS provider"), selection: $store.dnsMode) {
                    Text(L("از کانفیگ", "From configuration")).tag("config")
                    Text("Cloudflare · 1.1.1.1").tag("cloudflare")
                    Text("Google · 8.8.8.8").tag("google")
                    Text(L("دلخواه", "Custom")).tag("custom")
                }.disabled(engine.busy)
                if store.dnsMode == "custom" {
                    TextField("1.1.1.1 / https://…/dns-query", text: $store.customDNS)
                        .textFieldStyle(.roundedBorder).environment(\.layoutDirection, .leftToRight).disabled(engine.busy)
                }
                Text(L("در شروع اتصال اعمال می‌شود؛ DNS داخلی Xray برای مسیریابی است و DNS کل مک را تغییر نمی‌دهد.", "Applied at connection start to Xray routing. Does not change system-wide DNS."))
                    .font(.caption).foregroundStyle(.secondary)
            }.panel(dark: dark)
            VStack(alignment: .leading, spacing: 18) {
                Label(L("هویت این نصب", "Installation identity"), systemImage: "key.horizontal").font(.headline)
                identityRow("Device ID", value: store.deviceID)
                Divider()
                identityRow("Public Key · Ed25519", value: store.publicKey)
                Text(L("شناسهٔ این نصب است، نه سریال دستگاه. کلید خصوصی در Keychain نگه‌داری می‌شود؛ این کلید عمومی با کلید Reality سرور فرق دارد.", "Identifies this installation, not your hardware. Private key stays in Keychain. This is separate from a server’s Reality key."))
                    .font(.caption).foregroundStyle(.secondary)
            }.panel(dark: dark)
            VStack(alignment: .leading, spacing: 12) {
                Text("Armonix " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1")).font(.headline)
                Button(checkingUpdate ? L("در حال بررسی…", "Checking…") : L("بررسی به‌روزرسانی", "Check for updates")) { Task { await checkUpdate() } }.disabled(checkingUpdate)
                Text(L("نسخهٔ جدید با همان نام و شناسه روی اپ فعلی نصب می‌شود. نصب نسخهٔ دانلودشده نیاز به تأیید شما دارد.", "Updates retain the same app name and identity. Installing a downloaded update requires your confirmation.")).font(.caption).foregroundStyle(.secondary)
            }.panel(dark: dark)
            speedPanel
            DisclosureGroup(L("گزارش اتصال", "Connection log")) {
                ScrollView {
                    Text(engine.logs.isEmpty ? L("هنوز گزارشی ثبت نشده", "No logs yet") : engine.logs)
                        .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.frame(height: 180).environment(\.layoutDirection, .leftToRight)
                Text(L("گزارش ممکن است آدرس سرور را داشته باشد.", "Logs may include server addresses.")).font(.caption).foregroundStyle(.secondary)
            }.panel(dark: dark)
        }
    }
    private func checkUpdate() async {
        checkingUpdate = true; defer { checkingUpdate = false }
        do {
            var request = URLRequest(url: URL(string: "https://api.github.com/repos/alisalimi7466/Armonix/releases?per_page=20")!)
            request.timeoutInterval = 20
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 2_000_000,
                  let releases = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { throw URLError(.badServerResponse) }
            let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1"
            let candidate = releases.first { release in
                guard release["draft"] as? Bool != true, let tag = release["tag_name"] as? String,
                      tag.range(of: #"^v[0-9]+(\.[0-9]+)*$"#, options: .regularExpression) != nil,
                      String(tag.dropFirst()).compare(current, options: .numeric) == .orderedDescending,
                      let assets = release["assets"] as? [[String: Any]] else { return false }
                return assets.contains { $0["name"] as? String == "Armonix-macOS-AppleSilicon.zip" }
            }
            if let candidate, let tag = candidate["tag_name"] as? String,
               let url = URL(string: "https://github.com/alisalimi7466/Armonix/releases/tag/" + tag) {
                NSWorkspace.shared.open(url)
            } else { store.notice = L("نسخهٔ شما به‌روز است: ", "You’re up to date: ") + current }
        } catch { store.notice = L("بررسی به‌روزرسانی ممکن نشد؛ اتصال اینترنت را بررسی کن.", "Could not check for updates. Check your internet connection.") }
    }
    private func settingRow<Control: View>(_ title: String, symbol: String, @ViewBuilder control: () -> Control) -> some View {
        HStack { Label(title, systemImage: symbol); Spacer(); control() }
    }
    private func identityRow(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button { store.copy(value) } label: { Image(systemName: "doc.on.doc") }.buttonStyle(.plain).disabled(value.isEmpty)
                    .accessibilityLabel(L("کپی ", "Copy ") + title)
            }
            Text(value.isEmpty ? "—" : value).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                .environment(\.layoutDirection, .leftToRight)
        }
    }
    private func groupChip(_ id: String, title: String) -> some View {
        Button { store.selectedGroup = id } label: {
            Text(title).font(.callout.weight(.medium)).lineLimit(1).padding(.horizontal, 16).padding(.vertical, 11)
                .background(store.selectedGroup == id ? Palette.mint.opacity(0.20) : .primary.opacity(0.04), in: Capsule())
                .foregroundStyle(store.selectedGroup == id ? Palette.mint : .secondary)
                .contentShape(Capsule())
        }.buttonStyle(.plain)
    }
    private var navigation: some View {
        HStack(spacing: 10) {
            navItem(0, title: L("خانه", "Home"), symbol: "house")
            navItem(1, title: L("کانفیگ", "Configs"), symbol: "square.stack.3d.up")
            navItem(2, title: L("تنظیمات", "Settings"), symbol: "slider.horizontal.3")
        }
        .padding(9).frame(maxWidth: 560)
        .background(Palette.surface(dark), in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(.primary.opacity(0.04)).allowsHitTesting(false))
        .padding(.horizontal, 30).padding(.bottom, 18).padding(.top, 10)
        .simultaneousGesture(DragGesture(minimumDistance: 60).onEnded { value in
            guard !showImport, abs(value.translation.width) > 95, abs(value.translation.width) > abs(value.translation.height) * 2 else { return }
            let direction = value.translation.width < 0 ? 1 : -1
            tab = min(2, max(0, tab + (store.language == "fa" ? -direction : direction)))
        })
    }
    private func navItem(_ index: Int, title: String, symbol: String) -> some View {
        Button { tab = index } label: {
            HStack(spacing: 9) { Image(systemName: tab == index && index == 0 ? "house.fill" : symbol); Text(title) }
                .font(.callout.weight(.medium)).frame(maxWidth: .infinity).padding(.vertical, 13)
                .foregroundStyle(tab == index ? Palette.mint : .secondary)
                .background(tab == index ? Palette.mint.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 15))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(tab == index ? .isSelected : [])
    }
}

private struct Panel: ViewModifier {
    let dark: Bool
    func body(content: Content) -> some View {
        content.frame(maxWidth: .infinity, alignment: .leading).padding(16).background(Palette.surface(dark), in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(.primary.opacity(0.035)).allowsHitTesting(false))
    }
}
private extension View { func panel(dark: Bool) -> some View { modifier(Panel(dark: dark)) } }

private struct ImportSheet: View {
    @ObservedObject var store: AppModel
    @ObservedObject var engine: ProxyController
    @Environment(\.dismiss) private var dismiss
    @State private var kind = 0
    @State private var name = ""
    @State private var content = ""
    @State private var address = ""
    @State private var error: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text(L("یک مسیر تازه", "A new route")).font(.title2.bold())
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }.buttonStyle(.plain).disabled(store.importing)
                    .accessibilityLabel(L("بستن", "Close"))
            }
            Picker("", selection: $kind) { Text(L("کانفیگ", "Configuration")).tag(0); Text(L("اشتراک", "Subscription")).tag(1) }
                .pickerStyle(.segmented).labelsHidden().disabled(store.importing)
            TextField(L("نام دلخواه (اختیاری)", "Name (optional)"), text: $name).textFieldStyle(.roundedBorder)
            if kind == 0 {
                HStack {
                    Text(L("لینک اتصال، اشتراک یا JSON کلاینت", "Connection link, subscription or client JSON")).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button(L("چسباندن", "Paste")) { content = NSPasteboard.general.string(forType: .string) ?? "" }
                }
                TextEditor(text: $content).font(.system(.body, design: .monospaced))
                    .environment(\.layoutDirection, .leftToRight).frame(height: 220)
                    .padding(8).overlay(RoundedRectangle(cornerRadius: 10).stroke(.quaternary))
                if AppModel.subscriptionURL(content) != nil {
                    Label(L("لینک اشتراک تشخیص داده شد؛ با ذخیره، کانفیگ‌هایش دریافت می‌شوند.", "Subscription detected. Save to fetch its configurations."), systemImage: "link")
                        .font(.callout).foregroundStyle(.teal)
                }
                Text(L("VLESS، VMess، Trojan، Shadowsocks و JSON؛ لینک اشتراک هم خودکار دریافت می‌شود.", "VLESS, VMess, Trojan, Shadowsocks and JSON. Subscription URLs are fetched automatically."))
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                TextField("https://…", text: $address).textFieldStyle(.roundedBorder).environment(\.layoutDirection, .leftToRight)
                Text(L("اشتراک متنی، Base64 یا آرایهٔ Xray JSON. لینک فقط برای دریافت اشتراک استفاده می‌شود.", "Plain text, Base64 or Xray JSON arrays. The URL is used only to retrieve your subscription."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let error { Text(error).font(.callout).foregroundStyle(.red).textSelection(.enabled) }
            if store.importing { ProgressView(L("دریافت اشتراک…", "Fetching subscription…")) }
            HStack {
                if kind == 0 {
                    Button(L("واردکردن فایل", "Import file")) {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = false
                        if panel.runModal() == .OK, let url = panel.url {
                            do {
                                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                                guard size <= 2_097_152 else { throw ProxyError.invalid(L("فایل بیش از ۲ مگابایت است.", "File exceeds 2 MB.")) }
                                content = try String(contentsOf: url, encoding: .utf8)
                            } catch { self.error = error.localizedDescription }
                        }
                    }
                }
                Spacer()
                Button(L("انصراف", "Cancel")) { dismiss() }.disabled(store.importing)
                Button(L("ذخیره", "Save")) {
                    error = nil
                    let input = kind == 0 ? content : address
                    if AppModel.subscriptionURL(input) != nil || kind == 1 {
                        Task {
                            do { try await store.fetchSubscription(name: name, address: input, proxyAvailable: engine.ready); dismiss() }
                            catch { self.error = error.localizedDescription }
                        }
                    } else {
                        do { try store.addProfile(name: name, content: content); dismiss() }
                        catch { self.error = error.localizedDescription }
                    }
                }.buttonStyle(.borderedProminent).disabled(store.importing || (kind == 0 ? content.isEmpty : address.isEmpty))
            }
        }
        .padding(28).frame(width: 560)
        .preferredColorScheme(store.colorScheme)
        .environment(\.layoutDirection, store.language == "fa" ? .rightToLeft : .leftToRight)
        .interactiveDismissDisabled(store.importing)
    }
}
