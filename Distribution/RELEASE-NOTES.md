# Armonix 0.5.1 — Experimental TUN

Ready-to-run macOS app for **Apple Silicon (M1 and later), macOS 14+**. No Xcode or separate core download is required.

## Download and install / نصب

- Download **Armonix-macOS-AppleSilicon.zip** from Assets below; the automatic Source code archives are for development, not installation.
- Disconnect and quit the previous version, extract the ZIP, then move **Armonix.app** to Applications.
- This build has an ad-hoc integrity signature and is **not Apple-notarized**. Gatekeeper may require explicit approval for this specific trusted app in System Settings → Privacy & Security. Do not disable global system protections.
- **فایل ZIP اپ را از Assets دانلود کنید، اتصال نسخهٔ قبلی را قطع کنید و اپ را ببندید. ZIP را باز و Armonix.app را به Applications منتقل کنید. Xcode لازم نیست.**
- See **INSTALL-fa.md** for activation and network recovery. A Keychain prompt uses your Mac login password; enter it only in the system dialog.

## Animation update

Continuous star flight, flickering red/orange flame and gentle spacecraft/astronaut motion throughout connection. Animation pauses when hidden or sleeping, respects Reduce Motion, and uses 10 fps in Low Power Mode (20 fps normally).

## Included

Embedded Xray, profile/subscription management, flag avatars, isolated HTTPS latency tests and sorting, subscription filters, speed test, Persian/English, light/dark themes, space UI, energy-aware animation/metrics, system proxy mode and an experimental native utun mode.

## Experimental status — important

Privileged TUN activation, route/DNS restoration, crash recovery and actual IPv6/UDP/sleep-wake behavior have **not** been validated with administrator authorization on the user's Mac. Compilation, configuration validation and targeted tests are not production approval. The TUN mode is opt-in. The system proxy mode remains available.

No kill switch or universal DNS/IPv6 leak-protection claim is made. Local/special routes may remain outside TUN. There is no Developer ID identity or Apple notarization. This release must not be presented as a fully audited or stable VPN.

No personal profiles, subscription credentials or Keychain keys are included in these assets.

## Verification

Compare the downloaded ZIP's SHA-256 with **SHA256SUMS.txt**. The app and nested executables were ad-hoc signed and verified on macOS before packaging. The release workflow checks the archive checksum before publishing.

Source snapshot: https://github.com/alisalimi7466/Armonix/commit/fc7f9731f50e27d893635fb44554d623781e4b31
