import 'dart:async';
import 'package:anti_fraud_timestamp_camera/domain/entities/location_data.dart';
import 'package:anti_fraud_timestamp_camera/domain/entities/overlay_settings.dart';
import 'package:anti_fraud_timestamp_camera/src/core/true_time.dart';
import 'package:anti_fraud_timestamp_camera/src/services/camera_service.dart';
import 'package:anti_fraud_timestamp_camera/src/services/location_service.dart';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

/// Enumeration for app connectivity status.
enum ConnectivityStatus {
  /// Device has internet connectivity (verified via NTP).
  online,

  /// Device has no internet connectivity (offline mode active).
  offline,

  /// Connectivity status is unknown (initializing).
  unknown,
}

/// Central app state manager combining all services and domain logic.
///
/// This is a simple state class; consider migrating to Riverpod/BLoC
/// in production if more complex state management is needed.
class AppState extends ChangeNotifier {
  // Services
  final TrueTime _trueTime = TrueTime();
  final CameraService _cameraService = CameraService();
  final LocationService _locationService = LocationService();

  // State variables
  DateTime? _lastNtpSync;
  LocationData? _currentLocation;
  OverlaySettings _overlaySettings = OverlaySettings();
  ConnectivityStatus _connectivity = ConnectivityStatus.unknown;
  bool _isInitialized = false;
  Timer? _autoSyncTimer;

  // Getters
  bool get isInitialized => _isInitialized;
  DateTime? get lastNtpSync => _lastNtpSync;
  LocationData? get currentLocation => _currentLocation;
  OverlaySettings get overlaySettings => _overlaySettings;
  ConnectivityStatus get connectivity => _connectivity;

  /// Get current verified UTC time.
  DateTime get nowUtc => _trueTime.nowUtc();

  /// Check if time is verified via network.
  bool get isTimeVerified => _trueTime.isVerified;

  /// Get the camera service instance.
  CameraService get cameraService => _cameraService;

  /// Get the location service instance.
  LocationService get locationService => _locationService;

  /// Initialize the app state (camera, time, location).
  ///
  /// This should be called once on app startup before rendering UI.
  Future<void> initialize() async {
    if (_isInitialized) return;

    try {
      // Initialize camera.
      final cameraOk = await _cameraService.initialize();
      if (!cameraOk) {
        print('AppState: Camera initialization failed');
      }

      // Initialize time synchronization.
      await _trueTime.init();
      _lastNtpSync = DateTime.now();
      _connectivity = _trueTime.isVerified
          ? ConnectivityStatus.online
          : ConnectivityStatus.offline;

      // Try to get initial location.
      try {
        _currentLocation = await _locationService.getCurrentLocation();
      } catch (e) {
        print('AppState: Initial location fetch failed: $e');
      }

      _isInitialized = true;
      notifyListeners();

      // Auto-sync: retry NTP every 15s when offline, every 60s when online
      _autoSyncTimer = Timer.periodic(const Duration(seconds: 15), (_) => _autoSync());
    } catch (e) {
      print('AppState initialization error: $e');
    }
  }

  Future<void> _autoSync() async {
    try {
      final wasBefore = _connectivity;
      await _trueTime.init();
      final nowStatus = _trueTime.isVerified
          ? ConnectivityStatus.online
          : ConnectivityStatus.offline;
      bool changed = nowStatus != wasBefore;
      if (changed) {
        _connectivity = nowStatus;
        _lastNtpSync = DateTime.now();
      }
      // Retry location if we don't have it yet
      if (_currentLocation == null || _currentLocation?.address == null) {
        try {
          _currentLocation = await _locationService.getCurrentLocation();
          changed = true;
        } catch (_) {}
      }
      if (changed) notifyListeners();
    } catch (_) {}
  }

  /// Start the camera with the specified lens direction.
  Future<void> startCamera(CameraLensDirection lens) async {
    try {
      await _cameraService.startCamera(lens);
      notifyListeners();
    } catch (e) {
      print('AppState: Failed to start camera: $e');
    }
  }

  /// Flip the camera (front ↔ rear).
  Future<void> flipCamera() async {
    try {
      await _cameraService.flipCamera();
      notifyListeners();
    } catch (e) {
      print('AppState: Failed to flip camera: $e');
    }
  }

  /// Update the overlay settings.
  void setOverlaySettings(OverlaySettings settings) {
    _overlaySettings = settings;
    notifyListeners();
  }

  /// Fetch current location and update state.
  Future<void> updateLocation() async {
    try {
      _currentLocation = await _locationService.getCurrentLocation();
      notifyListeners();
    } catch (e) {
      print('AppState: Failed to update location: $e');
    }
  }

  /// Verify time via NTP and update connectivity state.
  Future<void> syncTime() async {
    try {
      await _trueTime.init();
      _lastNtpSync = DateTime.now();
      _connectivity = _trueTime.isVerified
          ? ConnectivityStatus.online
          : ConnectivityStatus.offline;
      notifyListeners();
    } catch (e) {
      print('AppState: Time sync failed: $e');
      _connectivity = ConnectivityStatus.offline;
      notifyListeners();
    }
  }

  /// Get formatted status indicator string.
  String getStatusIndicator() {
    return _connectivity == ConnectivityStatus.online
        ? '• Live generated'
        : '• Offline taken';
  }

  /// Get current local time formatted per overlay settings.
  String getFormattedTime(DateTime localDateTime) {
    if (_overlaySettings.use24HourFormat) {
      return '${localDateTime.hour.toString().padLeft(2, '0')}:${localDateTime.minute.toString().padLeft(2, '0')}:${localDateTime.second.toString().padLeft(2, '0')}';
    } else {
      final hour = localDateTime.hour % 12 == 0 ? 12 : localDateTime.hour % 12;
      final period = localDateTime.hour >= 12 ? 'PM' : 'AM';
      return '${hour.toString().padLeft(2, '0')}:${localDateTime.minute.toString().padLeft(2, '0')}:${localDateTime.second.toString().padLeft(2, '0')} $period';
    }
  }

  /// Get current local date formatted per overlay settings.
  String getFormattedDate(DateTime localDateTime) {
    if (_overlaySettings.useDdMmYyyyFormat) {
      return '${localDateTime.day.toString().padLeft(2, '0')}/${localDateTime.month.toString().padLeft(2, '0')}/${localDateTime.year}';
    } else {
      return '${localDateTime.month.toString().padLeft(2, '0')}/${localDateTime.day.toString().padLeft(2, '0')}/${localDateTime.year}';
    }
  }

  /// Dispose all resources.
  @override
  void dispose() {
    _autoSyncTimer?.cancel();
    _cameraService.dispose();
    super.dispose();
  }
}
