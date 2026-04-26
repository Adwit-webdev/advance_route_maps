import 'package:geolocator/geolocator.dart';

class LocationService {
  /// Requests permission if needed and retrieves the current device position.
  Future<Position?> getCurrentLocation() async {
    bool serviceEnabled;
    LocationPermission permission;

    // 1. Check if the device's GPS hardware is turned on
    serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      print('Location services are disabled by the user.');
      // You might want to return null or throw a custom exception here
      return null; 
    }

    // 2. Check current app permissions
    permission = await Geolocator.checkPermission();
    
    // 3. Request permissions if currently denied
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        print('Location permissions are denied by the user.');
        return null;
      }
    }
    
    // 4. Handle permanently denied permissions (user checked "Don't ask again")
    if (permission == LocationPermission.deniedForever) {
      print('Location permissions are permanently denied. Cannot request.');
      return null;
    }

    // 5. All checks passed. Get the high-accuracy location.
    try {
      return await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );
    } catch (e) {
      print('Failed to get current location: $e');
      return null;
    }
  }
}