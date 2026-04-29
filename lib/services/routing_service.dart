import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

class RouteResult {
  final List<LatLng> routePoints;
  final String duration;
  final int distanceMeters;
  final int fuelConsumptionMicroliters;
  final bool isEcoRoute;

  RouteResult({
    required this.routePoints,
    required this.duration,
    required this.distanceMeters,
    required this.fuelConsumptionMicroliters,
    required this.isEcoRoute,
  });
}

int calculateFuelMicroliters(int distanceMeters, int durationSeconds) {
  double baseFuelMicroliters = distanceMeters * 350.0;
  double expectedDurationSeconds = distanceMeters / 16.67;
  double timePenaltyMicroliters = 0.0;
  if (durationSeconds > expectedDurationSeconds) {
    double extraTimeInTraffic = durationSeconds - expectedDurationSeconds;
    timePenaltyMicroliters = extraTimeInTraffic * 833.0;
  }
  return (baseFuelMicroliters + timePenaltyMicroliters).round();
}

class RoutingService {
  final String? apiKey;
  RoutingService({this.apiKey});

  Future<List<RouteResult>> getRoutes(LatLng origin, LatLng destination) async {
    print('--- ROUTING DIAGNOSTIC ---');
    print('API Key being used: $apiKey');
    if (apiKey == null || apiKey!.isEmpty) {
      print('API Key is empty! .env failed to load');
      return [];
    }

    final String url = 'https://api.openrouteservice.org/v2/directions/driving-car?api_key=${apiKey!}&start=${origin.longitude},${origin.latitude}&end=${destination.longitude},${destination.latitude}';
    print('ORS Request URL: $url');

    try {
      final response = await http.get(
        Uri.parse(url),
        headers: {
          'Accept': 'application/json, application/geo+json, application/gpx+xml, img/png; charset=utf-8'
        },
      );

      print('ORS Response Status: ${response.statusCode}');

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final featuresList = data['features'] as List<dynamic>?;

        if (featuresList == null || featuresList.isEmpty) return [];

        List<RouteResult> finalRoutes = [];

        for (int i = 0; i < featuresList.length; i++) {
          final featureData = featuresList[i];
          final geometryCoordinates = featureData['geometry']['coordinates'] as List<dynamic>;
          
          final List<LatLng> parsedPoints = geometryCoordinates.map((coord) {
            return LatLng(coord[1].toDouble(), coord[0].toDouble());
          }).toList();

          final double distanceDouble = featureData['properties']['summary']['distance'].toDouble(); // meters
          final double durationDouble = featureData['properties']['summary']['duration'].toDouble(); // seconds
          
          final int distance = distanceDouble.round();
          final int durationMins = (durationDouble / 60).round();
          
          final int totalFuel = calculateFuelMicroliters(distance, durationDouble.round());

          finalRoutes.add(
            RouteResult(
              routePoints: parsedPoints,
              duration: '$durationMins mins',
              distanceMeters: distance,
              fuelConsumptionMicroliters: totalFuel,
              isEcoRoute: false, // We'll determine ecoRoute afterwards
            ),
          );
        }

        // Determine which route is the Eco route (lowest fuel)
        if (finalRoutes.isNotEmpty) {
          int minFuelIndex = 0;
          for (int i = 1; i < finalRoutes.length; i++) {
            if (finalRoutes[i].fuelConsumptionMicroliters < finalRoutes[minFuelIndex].fuelConsumptionMicroliters) {
              minFuelIndex = i;
            }
          }
          
          // Set isEcoRoute flag
          for (int i = 0; i < finalRoutes.length; i++) {
            if (i == minFuelIndex) {
              finalRoutes[i] = RouteResult(
                routePoints: finalRoutes[i].routePoints,
                duration: finalRoutes[i].duration,
                distanceMeters: finalRoutes[i].distanceMeters,
                fuelConsumptionMicroliters: finalRoutes[i].fuelConsumptionMicroliters,
                isEcoRoute: true,
              );
            }
          }
        }

        return finalRoutes;
      } else {
        print('❌ ORS ROUTING FAILED ❌');
        print('Status Code: ${response.statusCode}');
        print('Response Body: ${response.body}');
      }
    } catch (e) {
      print('🔥 CRITICAL PARSING ERROR: $e');
    }

    return [];
  }
}
