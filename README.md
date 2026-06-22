# Anti-Fraud Timestamp Camera (Scaffold)

Initial scaffold for the Anti-Fraud Timestamp Camera app.

Next steps:
- Implement True Time NTP engine
- Wire camera preview and WYSIWYG overlay pipeline

Quick setup:

1. Install dependencies:

```bash
flutter pub get
```

2. Add platform permissions:
- Android: update `android/app/src/main/AndroidManifest.xml` with camera, location, and storage permissions (see `android/README.md`).
- iOS: add `NSCameraUsageDescription`, `NSLocationWhenInUseUsageDescription`, `NSPhotoLibraryAddUsageDescription`, and `NSMicrophoneUsageDescription` to `Info.plist` (see `ios/README.md`).

3. Run the app on a device (camera APIs require a real device):

```bash
flutter run
```

