import 'dart:convert';
import 'dart:async';
import 'package:http/http.dart' as http;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter_polyline_points/flutter_polyline_points.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:geolocator/geolocator.dart';
import '../services/gemini_sensor_service.dart';
import '../services/routing_service.dart';
import '../data/pipelines/location_services.dart';
import '../data/pipelines/weather_service.dart';

class MainDashboard extends StatefulWidget {
  final String orsApiKey;
  final String geminiApiKey;
  final String weatherApiKey;

  const MainDashboard({
    Key? key,
    required this.orsApiKey,
    required this.geminiApiKey,
    required this.weatherApiKey,
  }) : super(key: key);

  @override
  _MainDashboardState createState() => _MainDashboardState();
}

class _MainDashboardState extends State<MainDashboard> {
  late GeminiSensorService geminiService;
  late RoutingService routingService;
  final MapController mapController = MapController();

  List<RouteResult> _availableRoutes = [];
  int _activeRouteIndex = 0;
  bool _isLoading = false;

  final List<Marker> _markers = [];
  final List<Polyline> _polylines = [];
  
  LatLng? _origin;
  LatLng? _destination;
  String _instructionText = "Tap map to set Origin";

  int _hazardsDetected = 0;
  String _latestHazardReason = "";

  StreamSubscription<UserAccelerometerEvent>? _sensorSubscription;
  final List<double> _zAxisBuffer = [];
  bool _isAnalyzingHardwareHazard = false;
  bool _isNavigating = false;
  String _fuelSavingsText = "";

  Future<void> _searchLocation(String query) async {
    if (query.isEmpty) return;
    
    setState(() {
      _isLoading = true;
    });

    final url = Uri.parse('https://nominatim.openstreetmap.org/search?q=${Uri.encodeComponent(query)}&format=json&limit=1');
    try {
      final response = await http.get(url, headers: {
        'User-Agent': 'TerraMetrics_Flutter_App'
      });
      
      if (!mounted) return;

      if (response.statusCode == 200) {
        final List data = json.decode(response.body);
        if (data.isNotEmpty) {
          final double lat = double.parse(data[0]['lat'].toString());
          final double lon = double.parse(data[0]['lon'].toString());
          mapController.move(LatLng(lat, lon), 13.0);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Location not found')),
          );
        }
      } else {
         ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Error: Failed to fetch location')),
          );
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error searching location: $e')),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  void initState() {
    super.initState();
    geminiService = GeminiSensorService(apiKey: widget.geminiApiKey);
    routingService = RoutingService(apiKey: widget.orsApiKey);
    _initSensors();
  }

  void _initSensors() {
    _sensorSubscription = userAccelerometerEventStream().listen((UserAccelerometerEvent event) {
      if (_isAnalyzingHardwareHazard) return;

      // Maintain ~2 second rolling buffer (assuming ~50Hz = 100 samples)
      _zAxisBuffer.add(event.z);
      if (_zAxisBuffer.length > 100) {
        _zAxisBuffer.removeAt(0);
      }

      // Check for structural jolt threshold
      if (event.z.abs() > 15.0) {
        _triggerHardwareHazard();
      }
    });
  }

  Future<void> _triggerHardwareHazard() async {
    setState(() {
      _isAnalyzingHardwareHazard = true;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Hardware jolt detected! Analyzing with Gemini...')),
    );

    // Snapshot buffer
    List<double> bufferSnapshot = List.from(_zAxisBuffer);
    
    // Call Gemini
    final result = await geminiService.analyzeSensorData(bufferSnapshot);

    if (!mounted) return;

    if (result['isHazard'] == true) {
      try {
        Position? position = await LocationService().getCurrentLocation();
        if (position != null) {
          setState(() {
            _hazardsDetected++;
            _latestHazardReason = result['reason'] ?? 'Unknown Hazard';
            
            _markers.add(
              Marker(
                point: LatLng(position.latitude, position.longitude), 
                width: 40,
                height: 40,
                child: const Icon(Icons.warning, color: Colors.red, size: 40),
              )
            );
          });

          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: Colors.red,
              content: Text('HAZARD: ${result['reason']}! Dropped at your live GPS coords.'),
            ),
          );
        }
      } catch (e) {
         ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error getting live GPS: $e')),
        );
      }
    }

    // Cooldown before next analysis
    await Future.delayed(const Duration(seconds: 5));
    if (mounted) {
      setState(() {
        _isAnalyzingHardwareHazard = false;
        _zAxisBuffer.clear();
      });
    }
  }

  Future<void> _checkLiveWeather(LatLng destination) async {
    final bool isSevere = await WeatherService().isSevereWeather(
      latitude: destination.latitude,
      longitude: destination.longitude,
      apiKey: widget.weatherApiKey,
    );

    if (mounted && isSevere) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Colors.orange,
          content: Text('SEVERE WEATHER DETECTED AT DESTINATION: Automatically re-routing to safe path.'),
        ),
      );
      
      setState(() {
        _markers.add(
          Marker(
            point: destination,
            width: 40,
            height: 40,
            child: const Icon(Icons.thunderstorm, color: Colors.orange, size: 40),
          )
        );
      });

      if (_availableRoutes.length > 1) {
        setState(() {
          _activeRouteIndex = 1; // Force alternative route
          _fuelSavingsText = "Weather Detour Active: Alternative Path Selected";
          _drawAllRoutes();
        });
      }
    }
  }

  @override
  void dispose() {
    _sensorSubscription?.cancel();
    super.dispose();
  }

  void _handleMapTap(TapPosition tapPosition, LatLng point) {
    setState(() {
      if (_origin == null) {
        _origin = point;
        _instructionText = "Tap map to set Destination";
        _markers.add(
          Marker(
            point: point,
            width: 40,
            height: 40,
            child: const Icon(Icons.location_on, color: Colors.blueAccent, size: 40),
          )
        );
      } else if (_destination == null) {
        _destination = point;
        _instructionText = "Route Active";
        _markers.add(
          Marker(
            point: point,
            width: 40,
            height: 40,
            child: const Icon(Icons.flag, color: Colors.indigo, size: 40),
          )
        );
        _fetchRoutes();
      } else {
        // Reset everything on third tap
        _origin = null;
        _destination = null;
        _markers.clear();
        _polylines.clear();
        _availableRoutes.clear();
        _hazardsDetected = 0;
        _latestHazardReason = "";
        _instructionText = "Tap map to set Origin";
      }
    });
  }

  Future<void> _fetchRoutes() async {
    if (_origin == null || _destination == null) return;
    
    setState(() {
      _isLoading = true;
    });

    final routes = await routingService.getRoutes(_origin!, _destination!);
    
    if (!mounted) return;
    
    setState(() {
      _availableRoutes = routes;
      _isLoading = false;
    });
    
    if (_availableRoutes.isNotEmpty) {
      if (_availableRoutes.length > 1) {
        int ecoIdx = _availableRoutes.indexWhere((r) => r.isEcoRoute);
        _activeRouteIndex = ecoIdx != -1 ? ecoIdx : 0;
        
        var maxFuelRoute = _availableRoutes.reduce(
          (a, b) => a.fuelConsumptionMicroliters > b.fuelConsumptionMicroliters ? a : b
        );
        var activeRoute = _availableRoutes[_activeRouteIndex];
        int saved = maxFuelRoute.fuelConsumptionMicroliters - activeRoute.fuelConsumptionMicroliters;
        if (saved > 0) {
           _fuelSavingsText = "Eco-Route Selected: Saved ${(saved / 1000000.0).toStringAsFixed(2)} Liters of fuel";
        } else {
           _fuelSavingsText = "";
        }
      } else {
        _activeRouteIndex = 0;
        _fuelSavingsText = "";
      }

      _drawAllRoutes();
      _checkLiveWeather(_destination!);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No routes found between these locations.')),
      );
    }
  }

  void _drawAllRoutes() {
    if (_availableRoutes.isEmpty) return;

    setState(() {
      _polylines.clear();
      
      if (_availableRoutes.length > 1) {
        int ghostIndex = _activeRouteIndex == 0 ? 1 : 0;
        RouteResult ghostRoute = _availableRoutes[_availableRoutes.length > 1 ? ghostIndex : 0]; // Safety guard
        
        _polylines.add(
          Polyline(
            points: ghostRoute.routePoints,
            color: Colors.red.withAlpha(128),
            strokeWidth: 5.0,
          ),
        );
      }

      RouteResult active = _availableRoutes[_activeRouteIndex];
      _polylines.add(
        Polyline(
          points: active.routePoints,
          color: Colors.green, // Solid green primary
          strokeWidth: 5.0,
        ),
      );
    });
    
    if (_polylines.isNotEmpty) {
      final bounds = LatLngBounds.fromPoints(_polylines.last.points);
      Future.delayed(const Duration(milliseconds: 100), () {
        if (mounted) {
           mapController.fitCamera(CameraFit.bounds(bounds: bounds, padding: const EdgeInsets.all(50)));
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('TerraMetrics Map', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        backgroundColor: Colors.green.shade800,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () async {
          setState(() => _isLoading = true);
          Position? pos = await LocationService().getCurrentLocation();
          if (pos != null && mounted) {
            setState(() {
              _origin = LatLng(pos.latitude, pos.longitude);
              _instructionText = "Tap map to set Destination";
              _markers.add(
                Marker(
                  point: _origin!,
                  width: 40,
                  height: 40,
                  child: const Icon(Icons.location_on, color: Colors.blueAccent, size: 40),
                )
              );
            });
            mapController.move(_origin!, 15.0);
          }
          if (mounted) setState(() => _isLoading = false);
        },
        backgroundColor: Colors.white,
        child: const Icon(Icons.my_location, color: Colors.blueAccent),
      ),
      body: Stack(
        children: [
          FlutterMap(
            mapController: mapController,
            options: MapOptions(
              initialCenter: const LatLng(22.9734, 78.6569), // Central India Dashboard
              initialZoom: 5.0,
              onTap: _handleMapTap,
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.terrametrics.prototype',
              ),
              PolylineLayer(
                polylines: _polylines,
              ),
              MarkerLayer(
                markers: _markers,
              ),
            ],
          ),
          
          // Search Bar
          Positioned(
            top: 20,
            left: 16,
            right: 16,
            child: SafeArea(
              child: Card(
                color: Colors.white,
                elevation: 4,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 4.0),
                  child: Row(
                    children: [
                      const Icon(Icons.search, color: Colors.grey),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          readOnly: _isNavigating,
                          decoration: InputDecoration(
                            hintText: _isNavigating ? "Navigation Active: Eco-Route" : (_instructionText == "Tap map to set Origin" ? "Search here..." : _instructionText),
                            border: InputBorder.none,
                            hintStyle: TextStyle(color: _isNavigating ? Colors.green : Colors.grey, fontWeight: _isNavigating ? FontWeight.bold : FontWeight.normal),
                          ),
                          style: const TextStyle(color: Colors.black87),
                          textInputAction: TextInputAction.search,
                          onSubmitted: (query) {
                            _searchLocation(query);
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          if (_isLoading)
             const Center(child: CircularProgressIndicator(color: Colors.green)),

          // Bottom Controls Panel
          Positioned(
            bottom: 20,
            left: 10,
            right: 10,
            child: Column(
              mainAxisSize: MainAxisSize.min, // Fix: Prevent column from expanding vertically and swallowing map touches
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_availableRoutes.isNotEmpty && _fuelSavingsText.isNotEmpty)
                  Card(
                    color: Colors.green.shade100,
                    margin: const EdgeInsets.only(bottom: 10),
                    child: Padding(
                      padding: const EdgeInsets.all(12.0),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.eco, color: Colors.green),
                          const SizedBox(width: 8),
                          Text(
                            _fuelSavingsText,
                             style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green, fontSize: 16),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (_availableRoutes.isNotEmpty)
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _isNavigating ? Colors.red : Colors.blue,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () {
                      setState(() {
                        if (_isNavigating) {
                          _isNavigating = false;
                          _instructionText = "Route Active";
                          if (_polylines.isNotEmpty) {
                            final bounds = LatLngBounds.fromPoints(_polylines.first.points);
                            mapController.fitCamera(CameraFit.bounds(bounds: bounds, padding: const EdgeInsets.all(50)));
                          }
                        } else {
                          _isNavigating = true;
                          if (_origin != null) {
                            mapController.move(_origin!, 17.0);
                          }
                        }
                      });
                    },
                    child: Text(
                      _isNavigating ? "End Route" : "Start Driving",
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
                    ),
                  ),
              ],
            ),
          )
        ],
      ),
    );
  }
}
