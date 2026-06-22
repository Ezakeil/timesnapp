
iOS native placeholders. Integrate Flutter iOS module later.

Add these keys to `Info.plist` with user-facing descriptions:

```xml
<key>NSCameraUsageDescription</key>
<string>Required to take photos and record video.</string>
<key>NSMicrophoneUsageDescription</key>
<string>Required to record audio with video.</string>
<key>NSLocationWhenInUseUsageDescription</key>
<string>Required to tag photos with location for reverse-geocoding.</string>
<key>NSPhotoLibraryAddUsageDescription</key>
<string>Required to save captured photos to the user's photo library.</string>
```

