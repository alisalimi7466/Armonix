# Armonix Android 0.1.0-alpha

First signed personal Android APK for **Android 8+ / ARM64 phones**. Embedded Xray; no manual core download and no Apple certificate required.

- Space theme, continuously animated spacecraft, astronaut and red/orange flame.
- Home, Configs and Settings; Persian/English and light/dark mode.
- VLESS/Trojan links, full Xray JSON, HTTPS text/Base64/JSON subscriptions, flags from profile names and subscription filters.
- Independent HTTPS latency measurements and sorting; live Xray traffic rates.
- Android VpnService with IPv4/IPv6 default routes. Armonix itself is excluded to avoid loops. Internet is marked verified only after an HTTPS probe succeeds.
- Android Keystore AES-GCM profile storage, no app backup, no telemetry, disabled core logs, bounded subscriptions and TLS verification.
- Hardware canvas; animation pauses in the background, slows in battery saver/thermal pressure and honors disabled system animation.

**Early alpha:** physical-device VPN operation, IPv6/UDP, suspend/resume and network changes remain untested. No kill switch claim. This is not full Mac feature parity: separate speed test, subscription refresh, public-key identity and VMess/Shadowsocks URI parsing are pending (full supported Xray JSON can be imported). HTTPS measurements estimate latency, not bandwidth. Imported config's first supported proxy outbound is used; arbitrary imported routing/inbounds/log paths are not applied.

Built with release compilation, parser unit tests and Android lint. APK is signed with a dedicated private owner key kept outside GitHub. See INSTALL-fa.md before installation. No personal server credentials are bundled.

Third-party core and license: Android/README.md and Android/THIRD-PARTY-LICENSE.txt in this repository. Compare the downloaded APK checksum with SHA256SUMS.txt.
