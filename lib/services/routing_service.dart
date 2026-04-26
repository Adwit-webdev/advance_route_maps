import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

class RouteResult {
  final String encodedPolyline;
  final String duration;
  final int distanceMeters;
  final int fuelConsumptionMicroliters;
  final bool isEcoRoute;

  RouteResult({
    required this.encodedPolyline,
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
    if (apiKey == null || apiKey!.isEmpty) {
      print('Warning: OpenRouteService API key is missing.');
      return [];
    }

    final String url = 'https://api.openrouteservice.org/v2/directions/driving-car/json';

    final Map<String, dynamic> body = {
      "coordinates": [
        [origin.longitude, origin.latitude],
        [destination.longitude, destination.latitude]
      ],
      "alternative_routes": {
        "target_count": 2,
        "weight_factor": 1.4
      }
    };

    try {
      final response = await http.post(
        Uri.parse(url),
        headers: {
          'Authorization': apiKey!,
          'Content-Type': 'application/json',
          'Accept': 'application/json, application/geo+json, application/gpx+xml, img/png; charset=utf-8'
        },
        body: json.encode(body),
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final routesList = data['routes'] as List<dynamic>?;

        if (routesList == null || routesList.isEmpty) return [];

        List<RouteResult> finalRoutes = [];

        for (int i = 0; i < routesList.length; i++) {
          final routeData = routesList[i];
          final String polyline = routeData['geometry'];
          final double distanceDouble = routeData['summary']['distance'].toDouble(); // meters
          final double durationDouble = routeData['summary']['duration'].toDouble(); // seconds
          
          final int distance = distanceDouble.round();
          final int durationMins = (durationDouble / 60).round();
          
          final int totalFuel = calculateFuelMicroliters(distance, durationDouble.round());

          finalRoutes.add(
            RouteResult(
              encodedPolyline: polyline,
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
                encodedPolyline: finalRoutes[i].encodedPolyline,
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
        print('ORS Error: ${response.statusCode} - ${response.body}');
      }
    } catch (e) {
      print('Error fetching ORS routes: $e');
    }

    return [];
  }
}
