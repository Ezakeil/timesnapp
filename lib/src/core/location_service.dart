import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';

/// Location and reverse-geocoding service.
class LocationService {
  Position? lastPosition;
  Placemark? lastPlacemark;

  LocationService();

  /// Initialize location: request permission and fetch a position/placemark.
  Future<void> initialize() async {
    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.deniedForever || permission == LocationPermission.denied) {
      // Permission not granted; leave values null.
      return;
    }

    try {
      lastPosition = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high);
      final placemarks = await placemarkFromCoordinates(lastPosition!.latitude, lastPosition!.longitude);
      if (placemarks.isNotEmpty) {
        lastPlacemark = placemarks.first;
      }
    } catch (e) {
      // Swallow errors; caller should handle nulls.
    }
  }

  String formattedAddress() {
    if (lastPlacemark == null) return '';
    final p = lastPlacemark!;
    final parts = <String>[];
    if (p.street != null && p.street!.isNotEmpty) parts.add(p.street!);
    if (p.locality != null && p.locality!.isNotEmpty) parts.add(p.locality!);
    if (p.postalCode != null && p.postalCode!.isNotEmpty) parts.add(p.postalCode!);
    if (p.country != null && p.country!.isNotEmpty) parts.add(p.country!);
    return parts.join(', ');
  }
}

