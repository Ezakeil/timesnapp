import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:timesnap/src/core/native_image_channel.dart';

// ---------------------------------------------------------------------------
// Gallery Saver
//
// Replaces image_gallery_saver (removed from pubspec) with a pure Dart
// implementation that:
//   • On Android: copies the file into the standard
//     /storage/emulated/0/DCIM/TimeSnap/ folder (which MediaStore picks up
//     automatically on Android 10+). For Android ≤9 we also request
//     WRITE_EXTERNAL_STORAGE permission.
//   • On iOS: copies the file into the app's Documents/Gallery/ folder
//     (accessible via Files.app) after requesting photo-library write
//     permission. On iOS 14+ full Photos access is NOT required; we use
//     the Documents directory which is always writable.
//   • Always also saves a copy in the app's own Documents directory so the
//     in-app gallery can find it without any storage permission.
//   • Returns the final saved path on success, or null on failure.
// ---------------------------------------------------------------------------

// ---------------------------------------------------------------------------
// Errors
// ---------------------------------------------------------------------------

/// Thrown by the save* functions when the user has denied (or not granted)
/// the gallery/photo-library write permission, so callers can distinguish
/// this from other save failures and surface an explanation to the user.
class GalleryPermissionDeniedException implements Exception {
  const GalleryPermissionDeniedException();

  @override
  String toString() =>
      'Gallery permission denied: cannot save to the photo library.';
}

// ---------------------------------------------------------------------------
// Permission helpers
// ---------------------------------------------------------------------------

/// Request write permission needed to save to external storage.
/// Returns true when we may proceed with the save.
Future<bool> requestGalleryWritePermission() async {
  if (Platform.isAndroid) {
    // Android 13+ (API 33+): no WRITE_EXTERNAL_STORAGE needed for DCIM.
    // Android ≤12: request legacy storage permission.
    final sdkVersion = await _androidSdkVersion();
    if (sdkVersion != null && sdkVersion >= 33) return true;

    final status = await Permission.storage.request();
    return status.isGranted;
  } else if (Platform.isIOS) {
    // Photos permission (addOnly) for iOS.
    final status = await Permission.photos.request();
    return status.isGranted || status.isLimited;
  }
  return true;
}

/// Attempt to read the Android SDK version from the environment.
/// Returns null when not on Android or when the value cannot be read.
Future<int?> _androidSdkVersion() async {
  if (!Platform.isAndroid) return null;
  try {
    // The SDK_INT is exposed via the system properties.
    final result = await Process.run('getprop', ['ro.build.version.sdk']);
    return int.tryParse((result.stdout as String).trim());
  } catch (_) {
    return null;
  }
}

// ---------------------------------------------------------------------------
// Directory resolution
// ---------------------------------------------------------------------------

/// Returns the primary destination directory for saved images.
///
/// Android: /storage/emulated/0/DCIM/TimeSnap/
/// iOS / other: <Documents>/Gallery/
Future<Directory> _primarySaveDirectory() async {
  if (Platform.isAndroid) {
    const path = '/storage/emulated/0/DCIM/TimeSnap';
    final dir = Directory(path);
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  } else {
    final docs = await getApplicationDocumentsDirectory();
    final gallery = Directory(p.join(docs.path, 'Gallery'));
    if (!await gallery.exists()) await gallery.create(recursive: true);
    return gallery;
  }
}

/// Returns the in-app documents directory used by the internal gallery.
Future<Directory> _appDocumentsDirectory() async {
  final docs = await getApplicationDocumentsDirectory();
  final gallery = Directory(p.join(docs.path, 'TimeSnap'));
  if (!await gallery.exists()) await gallery.create(recursive: true);
  return gallery;
}

// ---------------------------------------------------------------------------
// Core save helpers
// ---------------------------------------------------------------------------

/// Generate a unique filename with [prefix] and the current timestamp.
String _buildFilename(String prefix, String extension) {
  final ts = DateTime.now()
      .toIso8601String()
      .replaceAll(':', '-')
      .replaceAll('.', '-');
  return '${prefix}_$ts.$extension';
}

/// Copy [source] into [destDir] with the given [filename].
/// Returns the destination [File] on success, or null on failure.
Future<File?> _copyFileTo(
  File source,
  Directory destDir,
  String filename,
) async {
  try {
    final dest = File(p.join(destDir.path, filename));
    await source.copy(dest.path);
    return dest;
  } catch (e) {
    debugPrint('GallerySaver._copyFileTo error: $e');
    return null;
  }
}

/// Write [bytes] into [destDir] with [filename].
/// Returns the written [File] on success, or null on failure.
Future<File?> _writeBytesTo(
  Uint8List bytes,
  Directory destDir,
  String filename,
) async {
  try {
    final dest = File(p.join(destDir.path, filename));
    await dest.writeAsBytes(bytes, flush: true);
    return dest;
  } catch (e) {
    debugPrint('GallerySaver._writeBytesTo error: $e');
    return null;
  }
}

// ---------------------------------------------------------------------------
// Public API — save image bytes
// ---------------------------------------------------------------------------

/// Save raw image [bytes] (PNG or JPEG) to the device gallery.
///
/// [name] — optional base name without extension (default: 'timesnap_image').
/// [extension] — file extension without the dot (default: 'png').
///
/// The file is saved to:
///   • The OS gallery / DCIM directory (primary destination).
///   • The app's own Documents/TimeSnap/ folder (in-app gallery fallback).
///
/// Returns the primary saved path on success, null on failure.
Future<String?> saveImageToGallery(
  Uint8List bytes, {
  String? name,
  String extension = 'png',
}) async {
  final permitted = await requestGalleryWritePermission();
  if (!permitted) {
    debugPrint('GallerySaver: permission denied');
    throw const GalleryPermissionDeniedException();
  }

  final filename = _buildFilename(name ?? 'timesnap_image', extension);

  // iOS has no writable DCIM-equivalent directory — the only way to make a
  // file actually show up in the Photos app is via PHPhotoLibrary.
  if (Platform.isIOS) {
    final saved = await NativeImageChannel.saveImageBytesToPhotoLibrary(bytes);
    if (!saved) debugPrint('GallerySaver: PHPhotoLibrary image save failed');
  }

  // Save to OS gallery.
  final primaryDir = await _primarySaveDirectory();
  final primaryFile = await _writeBytesTo(bytes, primaryDir, filename);

  // Always save a copy in the app's own folder for the in-app gallery.
  final appDir = await _appDocumentsDirectory();
  await _writeBytesTo(bytes, appDir, filename);

  // On Android, notify MediaStore so the image shows up in the system gallery
  // immediately without waiting for the background scanner.
  if (Platform.isAndroid && primaryFile != null) {
    await _notifyMediaStore(primaryFile.path);
  }

  return primaryFile?.path;
}

// ---------------------------------------------------------------------------
// Public API — save image from file path
// ---------------------------------------------------------------------------

/// Save an existing image file at [sourcePath] to the device gallery.
///
/// [name] — optional base name; defaults to the source filename stem.
///
/// Returns the new gallery path on success, null on failure.
Future<String?> saveImageFileToGallery(
  String sourcePath, {
  String? name,
}) async {
  final permitted = await requestGalleryWritePermission();
  if (!permitted) {
    debugPrint('GallerySaver: permission denied');
    throw const GalleryPermissionDeniedException();
  }

  final source = File(sourcePath);
  if (!await source.exists()) {
    debugPrint('GallerySaver: source file not found: $sourcePath');
    return null;
  }

  if (Platform.isIOS) {
    final saved = await NativeImageChannel.saveFileToPhotoLibrary(sourcePath, isVideo: false);
    if (!saved) debugPrint('GallerySaver: PHPhotoLibrary image save failed');
  }

  final ext = p.extension(sourcePath).replaceFirst('.', '');
  final stem = name ?? p.basenameWithoutExtension(sourcePath);
  final filename = _buildFilename(stem, ext.isEmpty ? 'jpg' : ext);

  final primaryDir = await _primarySaveDirectory();
  final primaryFile = await _copyFileTo(source, primaryDir, filename);

  final appDir = await _appDocumentsDirectory();
  await _copyFileTo(source, appDir, filename);

  if (Platform.isAndroid && primaryFile != null) {
    await _notifyMediaStore(primaryFile.path);
  }

  return primaryFile?.path;
}

// ---------------------------------------------------------------------------
// Public API — save video from file path
// ---------------------------------------------------------------------------

/// Save a video file at [sourcePath] to the device gallery.
///
/// [name] — optional base name; defaults to the source filename stem.
///
/// Returns the new gallery path on success, null on failure.
Future<String?> saveVideoFileToGallery(
  String sourcePath, {
  String? name,
}) async {
  final permitted = await requestGalleryWritePermission();
  if (!permitted) {
    debugPrint('GallerySaver: permission denied');
    throw const GalleryPermissionDeniedException();
  }

  final source = File(sourcePath);
  if (!await source.exists()) {
    debugPrint('GallerySaver: source video not found: $sourcePath');
    return null;
  }

  if (Platform.isIOS) {
    final saved = await NativeImageChannel.saveFileToPhotoLibrary(sourcePath, isVideo: true);
    if (!saved) debugPrint('GallerySaver: PHPhotoLibrary video save failed');
  }

  final ext = p.extension(sourcePath).replaceFirst('.', '');
  final stem = name ?? p.basenameWithoutExtension(sourcePath);
  final filename = _buildFilename(stem, ext.isEmpty ? 'mp4' : ext);

  // Videos go into DCIM/TimeSnap on Android, Gallery/ on iOS.
  final primaryDir = await _primarySaveDirectory();
  final primaryFile = await _copyFileTo(source, primaryDir, filename);

  final appDir = await _appDocumentsDirectory();
  await _copyFileTo(source, appDir, filename);

  if (Platform.isAndroid && primaryFile != null) {
    await _notifyMediaStore(primaryFile.path);
  }

  return primaryFile?.path;
}

// ---------------------------------------------------------------------------
// MediaStore notification (Android only)
// ---------------------------------------------------------------------------

/// Tell the Android MediaStore that a new file exists at [filePath].
/// This makes it visible in the system gallery without waiting for the
/// periodic background scan.
Future<void> _notifyMediaStore(String filePath) async {
  if (!Platform.isAndroid) return;
  try {
    // Use the 'am broadcast' intent to trigger a media scan for this file.
    await Process.run('am', [
      'broadcast',
      '-a',
      'android.intent.action.MEDIA_SCANNER_SCAN_FILE',
      '-d',
      'file://$filePath',
    ]);
  } catch (e) {
    // Non-fatal — the background scanner will eventually pick it up.
    debugPrint('GallerySaver._notifyMediaStore error (non-fatal): $e');
  }
}

// ---------------------------------------------------------------------------
// Utility
// ---------------------------------------------------------------------------

/// Return all files saved by this app in its own Documents/TimeSnap/ folder.
/// Sorted newest-first.
Future<List<File>> listAppSavedMedia() async {
  try {
    final appDir = await _appDocumentsDirectory();
    final files = await appDir
        .list(recursive: false)
        .where((e) => e is File)
        .cast<File>()
        .toList();

    files.sort((a, b) {
      return b.statSync().modified.compareTo(a.statSync().modified);
    });

    return files;
  } catch (e) {
    debugPrint('GallerySaver.listAppSavedMedia error: $e');
    return [];
  }
}

/// Delete a file saved by this app. Returns true on success.
Future<bool> deleteAppMedia(String filePath) async {
  try {
    final file = File(filePath);
    if (await file.exists()) {
      await file.delete();
      return true;
    }
    return false;
  } catch (e) {
    debugPrint('GallerySaver.deleteAppMedia error: $e');
    return false;
  }
}