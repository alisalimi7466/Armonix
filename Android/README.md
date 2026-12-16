# Armonix Android 0.1.0-alpha

Native personal Android app, Android 8+ (API 26), with a continuous space scene, Home/Configs/Settings, Persian/English, light/dark mode, encrypted local profile storage, VLESS/Trojan links and full Xray JSON, HTTPS/base64/JSON subscriptions, flags from profile names, subscription filters and real HTTPS latency sorting.

This is an early Android alpha, not feature parity with macOS. Physical-device VPN, IPv6/UDP, suspend/resume and network-change testing are pending. No kill switch claim. Speed test, subscription refresh, public-key identity and full protocol-link coverage are pending. Invalid entries are skipped; no successful import is reported unless at least one supported profile exists. Logs are disabled; imported inbounds, file logs, routing and local file references are not executed. The first supported proxy outbound is used for all tunnel traffic. App backup is disabled. Credentials are encrypted with an Android Keystore AES-GCM key.

Android VpnService creates both IPv4 and IPv6 default routes and hands a duplicate TUN descriptor to the embedded Xray core. Armonix's own package is excluded to avoid routing loops: its subscription retrieval and core sockets use the underlying network. Other apps use the VPN while it is active. Internet verification uses an HTTPS probe through Xray, not merely a running service indicator. Each profile latency test creates an independent Xray probe instance, sequentially to bound resources.

## Build

JDK 17, Gradle 8.11.1 and Android SDK 35 are required. Obtain `libv2ray.aar` from the exact upstream release below and place it in `app/libs/`. Verify SHA-256 before building. Run `gradle :app:testReleaseUnitTest :app:assembleRelease`. GitHub Actions automates this and verifies the dependency. Release APK signing is done with a private owner key kept outside the public source tree. Never upload keystores, signing passwords or personal subscriptions.

## Third-party code

AndroidLibXrayLite v26.12.11 by 2dust: https://github.com/2dust/AndroidLibXrayLite/tree/v26.12.11
AAR: https://github.com/2dust/AndroidLibXrayLite/releases/download/v26.12.11/libv2ray.aar
SHA-256: `228e169a49c44a7f49474c8eff900201c035f2e1abe16088dfeeaee491544d20`
License: LGPL-3.0, included as `THIRD-PARTY-LICENSE.txt`. Xray-core: MPL-2.0, https://github.com/XTLS/Xray-core. The AAR includes additional Go dependencies; see the pinned upstream go.mod/go.sum for notices and source. No affiliation or endorsement implied.
