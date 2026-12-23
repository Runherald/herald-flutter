## 0.2.0

Released 2026-12-23. Wraps the native Herald SDKs 0.8.2, so an update also brings every native change from 0.8.0 to 0.8.2.

### Added

- `HeraldAnchor(id: 'log-workout', child: ...)` registers its child as a tooltip anchor (moved after each frame it changed, removed on dispose), through an invisible stand-in view over the window on iOS and Android. Before, tooltip campaigns never showed in Flutter apps.

### Changed

- iOS: the `herald-ios` Swift package is pinned to `.upToNextMinor(from: "0.8.2")` instead of `from: "0.7.0"`, so a 0.9 release (which may break on 0.x) is never picked up without a plugin update.

### Fixed

- iOS: a tap on another plugin's notification is left to that plugin.

## 0.1.0

Released 2026-12-08. On pub.dev since 2026-12-09. First version: wraps the native Herald SDKs 0.7.0 (iOS through Swift Package Manager, Android through JitPack). Banners: `Herald.banner(placement)`, `logBannerImpression` and `logBannerClick` (data only; draw it yourself).
`Herald.experience(key)` returns the person's experience value.
