import 'package:anti_fraud_timestamp_camera/domain/entities/location_data.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';

/// Service for fetching device location and reverse-geocoding addresses.
class LocationService {
  /// Singleton instance.
  static final LocationService _instance = LocationService._internal();

  /// Factory constructor returns singleton.
  factory LocationService() {
    return _instance;
  }

  LocationService._internal();

  /// Check if location services are enabled on the device.
  Future<bool> isLocationServiceEnabled() async {
    return await Geolocator.isLocationServiceEnabled();
  }

  /// Request location permission from the user.
  ///
  /// Returns the permission status after the request.
  Future<LocationPermission> requestPermission() async {
    return await Geolocator.requestPermission();
  }

  /// Check the current location permission status.
  Future<LocationPermission> checkPermission() async {
    return await Geolocator.checkPermission();
  }

  /// Fetch the current device location.
  ///
  /// Returns a [LocationData] object with coordinates, accuracy, and optional
  /// reverse-geocoded address. Returns null if location is unavailable.
  Future<LocationData?> getCurrentLocation({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    try {
      // Check permissions.
      final permission = await checkPermission();
      if (permission == LocationPermission.denied) {
        await requestPermission();
      }

      // Fetch current position.
      final position = await Geolocator.getCurrentPosition(
        timeLimit: timeout,
      );

      // Attempt reverse geocoding to get address.
      String? address;
      try {
        final placemarks = await placemarkFromCoordinates(
          position.latitude,
          position.longitude,
        );

        if (placemarks.isNotEmpty) {
          final place = placemarks.first;
          // Format: "Street, Town/City, Postcode, Country"
          final parts = <String>[];
          if (place.street?.isNotEmpty ?? false) parts.add(place.street!);
          if (place.locality?.isNotEmpty ?? false) parts.add(place.locality!);
          if (place.postalCode?.isNotEmpty ?? false) parts.add(place.postalCode!);
          if (place.country?.isNotEmpty ?? false) parts.add(place.country!);
          address = parts.join(', ');
        }
      } catch (e) {
        print('Reverse geocoding failed: $e');
        // Continue without address if geocoding fails.
      }

      return LocationData(
        latitude: position.latitude,
        longitude: position.longitude,
        accuracy: position.accuracy,
        altitude: position.altitude,
        speed: position.speed,
        address: address,
        timezoneIdentifier: null, // Will be determined via timezone_package in Step 2
        timestampMs: position.timestamp?.millisecondsSinceEpoch ?? DateTime.now().millisecondsSinceEpoch,
      );
    } catch (e) {
      print('Location fetch failed: $e');
      return null;
    }
  }

  /// Start listening to location updates.
  ///
  /// Returns a stream of [LocationData] objects as they become available.
  Stream<LocationData> getLocationUpdates({
    Duration interval = const Duration(seconds: 5),
  }) async* {
    final locationSettings = LocationSettings(
      distanceFilter: 0, // Update on every change
      timeLimit: interval,
    );

    await for (final position in Geolocator.getPositionStream(
      locationSettings: locationSettings,
    )) {
      // Reverse geocode if needed.
      String? address;
      try {
        final placemarks = await placemarkFromCoordinates(
          position.latitude,
          position.longitude,
        );

        if (placemarks.isNotEmpty) {
          final place = placemarks.first;
          final parts = <String>[];
          if (place.street?.isNotEmpty ?? false) parts.add(place.street!);
          if (place.locality?.isNotEmpty ?? false) parts.add(place.locality!);
          if (place.postalCode?.isNotEmpty ?? false) parts.add(place.postalCode!);
          if (place.country?.isNotEmpty ?? false) parts.add(place.country!);
          address = parts.join(', ');
        }
      } catch (e) {
        // Ignore geocoding errors in stream.
      }

      yield LocationData(
        latitude: position.latitude,
        longitude: position.longitude,
        accuracy: position.accuracy,
        altitude: position.altitude,
        speed: position.speed,
        address: address,
        timezoneIdentifier: null,
        timestampMs:
            position.timestamp?.millisecondsSinceEpoch ?? DateTime.now().millisecondsSinceEpoch,
      );
    }
  }
}
