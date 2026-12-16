# Armonix 1.1

One app name and version on both platforms. Install this update over the existing Armonix app; do not uninstall or create a separate app. Existing bundle/package identifiers and the Android signing key are preserved.

## Launch animation rebuilt

The spacecraft rests on a visible ground launch pad with no flame. After Launch, ignition begins after 0.45 seconds and grows gradually while the craft remains on the pad. Lift-off starts after 2.4 seconds. The spacecraft rises smoothly as the launch pad, clouds and labeled atmospheric layers move down through the camera. The sky darkens and star movement continues throughout the flight. The astronaut floats alongside the craft after lift-off.

The macOS renderer now uses an explicit live NSView clock instead of implicit SwiftUI layout transitions. A live test advanced over 100 frames in four seconds. Android uses the same deterministic flight phases and Canvas world/camera model; tests render distinct PNG frames across ignition, lift-off and continued ascent. See Armonix-launch.gif for the animation preview.

Rendering stops while hidden. Battery saver lowers frame rate rather than skipping the launch. System reduced-motion accessibility preferences remain respected.

## App updates and macOS prompts

Both apps display version 1.1 and offer Check for updates in Settings. This checks GitHub Releases and opens the newer release for download; it does not silently replace the app or bypass the operating system's installation approval.

macOS server selection now saves only its non-secret selection identifier in normal preferences instead of rewriting the entire Keychain vault. Server credentials and the installation private key remain in Keychain. Use Always Allow for Armonix's own Keychain items from a fixed Applications location. Ad-hoc signing can still require approval after an app update. System proxy/TUN changes still need administrator authorization; this release does not install a permanent privileged service.

## Install and limitations

- macOS: Apple Silicon, macOS 14+. Quit/disconnect the previous version, extract the ZIP and replace Armonix.app in Applications. No Xcode or separate core download. Ad-hoc signed; not Apple-notarized. Gatekeeper may require explicit approval for this specific app.
- Android: Android 8+, ARM64. Install the APK over the previous app to retain encrypted profiles. Signed with the same private owner key as the previous Android release.

Experimental network status remains unchanged: privileged macOS TUN/DNS recovery and physical-device Android IPv6/UDP/suspend/network-change behavior have not been comprehensively validated. No kill switch claim. Android does not yet have every macOS feature. No personal server credentials or private signing material are bundled.

Checksums, nested macOS signatures, Android v2/v3 signature, release builds, model/parser tests and flight-rendering tests are checked before publication.
