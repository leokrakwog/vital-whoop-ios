# Changelog

## 0.2.0 (build 2)

- Added the generated `UILaunchScreen` Info.plist entry to remove legacy letterboxed rendering on modern iPhones.
- Updated the GitHub Actions iOS build runner to `xcode-27`, matching the iOS 27.3 device environment.
- Made the Today readiness panel more resilient to narrow phone widths.
- Prevented long metric labels such as “Respirazione” from wrapping awkwardly in the metric grid.
- Added a separate latest-heart-rate field so live BLE readings are not mislabeled as daily averages.
- Connected received HR/RR notifications to the local daily snapshot repository; demo fixtures are excluded from real-data storage.

This release does not yet change the WHOOP BLE protocol implementation. Device discovery and data decoding still require validation with the physical WHOOP 5.0.
