# Armonix 1.1

Armonix keeps one app name, with version 1.1 on macOS and Android. The launch sequence now begins on a ground pad without a flame, ramps ignition, lifts off, and crosses animated atmospheric layers into space. See the latest release for both installers and an animated preview. Updates preserve the existing bundle/package identities. Check for updates in Settings opens newer GitHub releases for download and normal OS-approved installation.

macOS: Apple Silicon / macOS 14+. Android: ARM64 / Android 8+. The network-testing limitations below remain applicable. macOS Keychain approval and network administrator authorization are separate; server selection no longer rewrites Keychain credentials.

# Armonix 0.5.1

Continuous space animation restored during connection. Hidden windows pause rendering; Low Power Mode uses 10 fps. Existing experimental TUN limitations still apply.

# Armonix

A personal macOS client built with SwiftUI and an embedded Xray core. Current source: **0.5.0, experimental TUN**. Apple Silicon; macOS 14+.

## Build and run

Open `V2RayPersonal.xcodeproj` in Xcode, select `V2RayPersonal` / `My Mac`, and run. The app product is named Armonix. The legacy bundle identifier is retained to preserve existing local Keychain data. The project includes the arm64 core and routing data; users do not need to download a core separately.

Command-line release build:

```sh
xcodebuild -project V2RayPersonal.xcodeproj -scheme V2RayPersonal -configuration Release -derivedDataPath work/DerivedData CODE_SIGNING_ALLOWED=NO build
python3 Tools/package.py work/DerivedData/Build/Products/Release/Armonix.app work/Release
```

The packaging script ad-hoc signs the app and nested executables, checks their signatures, and produces a ZIP with SHA-256. It does **not** create a Developer ID signature or notarization. A regular Xcode installation is required to build. No paid developer identity was available during development.

## Features

- Persian/English UI, light/dark/system appearance, space theme, launch animation and Reduce Motion support.
- VLESS, VMess, Trojan, Shadowsocks and Xray client JSON; supported TCP/WebSocket/gRPC/XHTTP/HTTPUpgrade options.
- Manual profiles and HTTP(S) subscriptions with explicit HTTP opt-in, Base64/JSON imports, group filters and country-flag avatars read from profile names.
- Per-profile HTTPS latency tests via isolated cores, latency sorting, live transfer counters and on-demand speed test.
- Keychain storage, restricted child environments, configuration validation, log redaction and bounded downloads.
- Low Power/thermal/visibility-aware UI work, suspended background metrics, bounded event-driven connectivity checks.
- System SOCKS proxy mode with restoration, plus an **experimental native utun adapter** requiring administrator authorization.

## Experimental global TUN

Read [the activation and recovery guide](Docs/START-HERE-fa.md) and [TUN security notes](Docs/SECURITY-TUN.md) before enabling it. This is a local TUN implementation, not an Apple Network Extension or an iOS client. The privileged helper runs a fixed TUN-to-local-SOCKS bridge; imported profiles run without root privileges. Default internet IPv4/IPv6 routes and active-service DNS are changed and restored on stop. LAN/special routes may stay outside the tunnel. There is no kill switch or universal leak-protection claim.

**Privileged activation, route/DNS restoration, crash recovery, sleep/wake and actual UDP/IPv6 behavior have not yet been validated on the user's Mac.** Successful compilation and configuration tests are not production approval. Existing VPNs and complex chained profiles are not supported in this mode.

## Tests

```sh
sh Tools/test.sh
```

This runs local deterministic parsing/model/security/energy tests and Xray configuration validation. Optional `Tests/metrics_smoke.py` and the network check harness require network/socket access. Their synthetic test profiles contain no real account credentials. Runtime output belongs under ignored `work/`.

## Privacy and licensing

No user profiles, subscription tokens, Keychain entries or personal device keys are included in this repository. Those are created/stored on each user's own Mac. Do not commit credentials or subscription URLs.

Xray-core 26.11.9 is an unmodified embedded third-party executable; its MPL-2.0 notice is in [Resources/Core/LICENSE](Resources/Core/LICENSE). Source and release: https://github.com/XTLS/Xray-core/tree/v26.11.9 . Routing data accompanies that distribution. Any redistribution must preserve applicable third-party notices. No open-source license for the original app code has been selected; a private backup does not imply a public license grant.

## Backup and ownership

Keep this repository under your own GitHub account and keep an independent local clone or Git bundle. Account access, repository permissions and service availability remain under the account/provider's control; this project cannot guarantee perpetual access to GitHub itself.
