import 'dart:io';

import 'package:open_file/open_file.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

// ---------------------------------------------------------------------------
// Gallery Browser
//
// Replaces photo_manager (removed from pubspec) with a pure Dart/permission_handler
// approach that:
//   • Scans the app's documents directory for images saved by this app.
//   • Also scans the standard Android DCIM / Pictures directories when
//     READ_EXTERNAL_STORAGE or READ_MEDIA_IMAGES permission is granted,
//     so the user's full Camera Roll is accessible on Android 13+.
//   • Opens any file in the system viewer via open_file.
// ---------------------------------------------------------------------------

/// Supported image extensions for gallery scanning.
const _imageExtensions = {'.jpg', '.jpeg', '.png', '.heic', '.heif', '.webp'};

/// Supported video extensions for gallery scanning.
const _videoExtensions = {'.mp4', '.mov', '.avi', '.mkv', '.3gp'};

// ---------------------------------------------------------------------------
// Permission helpers
// ---------------------------------------------------------------------------

/// Request and check media read permission (images).
/// On Android 13+ uses READ_MEDIA_IMAGES; falls back to READ_EXTERNAL_STORAGE
/// on older versions. Returns true when access is granted.
Future<bool> requestGalleryReadPermission() async {
  if (Platform.isAndroid) {
    // Android 13+ (API 33+) uses granular media permissions.
    PermissionStatus status = await Permission.photos.request();
    if (status.isGranted) return true;

    // Fall back to legacy storage permission on older Android.
    status = await Permission.storage.request();
    return status.isGranted || status.isLimited;
  } else if (Platform.isIOS) {
    final status = await Permission.photos.request();
    return status.isGranted || status.isLimited;
  }
  // Desktop / other: no runtime permission needed.
  return true;
}

/// Check if the app already has gallery read permission without prompting.
Future<bool> hasGalleryReadPermission() async {
  if (Platform.isAndroid) {
    if (await Permission.photos.isGranted) return true;
    return await Permission.storage.isGranted;
  } else if (Platform.isIOS) {
    final status = await Permission.photos.status;
    return status.isGranted || status.isLimited;
  }
  return true;
}

// ---------------------------------------------------------------------------
// Directory resolution
// ---------------------------------------------------------------------------

/// Returns a list of directories to search for media, in priority order.
/// The app's own documents folder is always included first (our saved images).
/// Then DCIM / Pictures on Android (if permission granted), or the Photos
/// directory on iOS (read-only via permission).
Future<List<Directory>> _getSearchDirectories() async {
  final dirs = <Directory>[];

  // Always search our own app documents directory.
  try {
    final appDocs = await getApplicationDocumentsDirectory();
    if (await appDocs.exists()) dirs.add(appDocs);
  } catch (_) {}

  if (Platform.isAndroid) {
    // Standard external storage paths where camera apps write to.
    final candidates = [
      '/storage/emulated/0/DCIM/Camera',
      '/storage/emulated/0/DCIM',
      '/storage/emulated/0/Pictures',
      '/storage/emulated/0/Download',
    ];
    for (final path in candidates) {
      final d = Directory(path);
      if (await d.exists()) dirs.add(d);
    }
  }

  return dirs;
}

// ---------------------------------------------------------------------------
// Core scan functions
// ---------------------------------------------------------------------------

/// Recursively list all image files inside [dir].
Future<List<File>> _scanImagesInDirectory(Directory dir) async {
  final results = <File>[];
  try {
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        final ext = entity.path.toLowerCase();
        if (_imageExtensions.any(ext.endsWith)) {
          results.add(entity);
        }
      }
    }
  } catch (_) {}
  return results;
}

/// Recursively list all video files inside [dir].
Future<List<File>> _scanVideosInDirectory(Directory dir) async {
  final results = <File>[];
  try {
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        final ext = entity.path.toLowerCase();
        if (_videoExtensions.any(ext.endsWith)) {
          results.add(entity);
        }
      }
    }
  } catch (_) {}
  return results;
}

// ---------------------------------------------------------------------------
// Public API — images
// ---------------------------------------------------------------------------

/// Return all image files accessible to the app, sorted newest-first.
///
/// Requests gallery permission if not already granted.
/// Returns an empty list if permission is denied.
Future<List<File>> getAllGalleryImages() async {
  final hasPermission = await requestGalleryReadPermission();
  if (!hasPermission) return [];

  final dirs = await _getSearchDirectories();
  final all = <File>[];

  for (final dir in dirs) {
    all.addAll(await _scanImagesInDirectory(dir));
  }

  // Deduplicate by canonical path.
  final seen = <String>{};
  final unique = all.where((f) => seen.add(f.path)).toList();

  // Sort newest-first by last-modified timestamp.
  unique.sort((a, b) {
    final aStat = a.statSync();
    final bStat = b.statSync();
    return bStat.modified.compareTo(aStat.modified);
  });

  return unique;
}

/// Return the [File] for the most recently modified image, or null.
Future<File?> getLatestGalleryImage() async {
  final images = await getAllGalleryImages();
  return images.isEmpty ? null : images.first;
}

/// Return the file path of the most recently modified image, or null.
Future<String?> getLatestGalleryImagePath() async {
  final file = await getLatestGalleryImage();
  return file?.path;
}

/// Return the file path of the most recently modified media (image or video).
Future<String?> getLatestGalleryMediaPath() async {
  final files = await getAllGalleryMedia();
  return files.isEmpty ? null : files.first.path;
}

// ---------------------------------------------------------------------------
// Public API — videos
// ---------------------------------------------------------------------------

/// Return all video files accessible to the app, sorted newest-first.
Future<List<File>> getAllGalleryVideos() async {
  final hasPermission = await requestGalleryReadPermission();
  if (!hasPermission) return [];

  final dirs = await _getSearchDirectories();
  final all = <File>[];

  for (final dir in dirs) {
    all.addAll(await _scanVideosInDirectory(dir));
  }

  final seen = <String>{};
  final unique = all.where((f) => seen.add(f.path)).toList();

  unique.sort((a, b) {
    final aStat = a.statSync();
    final bStat = b.statSync();
    return bStat.modified.compareTo(aStat.modified);
  });

  return unique;
}

/// Return the [File] for the most recently modified video, or null.
Future<File?> getLatestGalleryVideo() async {
  final videos = await getAllGalleryVideos();
  return videos.isEmpty ? null : videos.first;
}

// ---------------------------------------------------------------------------
// Public API — mixed media
// ---------------------------------------------------------------------------

/// Return all images AND videos combined, sorted newest-first.
Future<List<File>> getAllGalleryMedia() async {
  final images = await getAllGalleryImages();
  final videos = await getAllGalleryVideos();

  final combined = [...images, ...videos];

  final seen = <String>{};
  final unique = combined.where((f) => seen.add(f.path)).toList();

  unique.sort((a, b) {
    final aStat = a.statSync();
    final bStat = b.statSync();
    return bStat.modified.compareTo(aStat.modified);
  });

  return unique;
}

/// Return just the paths for all media (images + videos), newest-first.
Future<List<String>> getAllGalleryMediaPaths() async {
  final files = await getAllGalleryMedia();
  return files.map((f) => f.path).toList();
}

// ---------------------------------------------------------------------------
// Open in system viewer
// ---------------------------------------------------------------------------

/// Open [filePath] in the device's default system viewer / share sheet.
/// Returns true if the system viewer was launched successfully.
Future<bool> openFileInSystemViewer(String filePath) async {
  try {
    final result = await OpenFile.open(filePath);
    return result.type == ResultType.done;
  } catch (e) {
    return false;
  }
}

/// Open the latest gallery image in the system viewer.
/// Returns true if launched, false if no image found or launch failed.
Future<bool> openLatestInSystemViewer() async {
  final path = await getLatestGalleryImagePath();
  if (path == null) return false;
  return openFileInSystemViewer(path);
}

// ---------------------------------------------------------------------------
// Thumbnail helpers
// ---------------------------------------------------------------------------

/// Check whether [filePath] is a recognised image format.
bool isImageFile(String filePath) {
  final lower = filePath.toLowerCase();
  return _imageExtensions.any(lower.endsWith);
}

/// Check whether [filePath] is a recognised video format.
bool isVideoFile(String filePath) {
  final lower = filePath.toLowerCase();
  return _videoExtensions.any(lower.endsWith);
}