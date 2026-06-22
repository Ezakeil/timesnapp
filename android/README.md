Android native placeholders. Integrate Flutter Android module later.

Required permissions (add to `AndroidManifest.xml` inside `<manifest>`):

```xml
<uses-permission android:name="android.permission.CAMERA" />
<uses-permission android:name="android.permission.RECORD_AUDIO" />
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />
<uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" />
<uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" />
```

For Android 10+ use MediaStore APIs to save images; the app uses `image_gallery_saver` which handles this.

