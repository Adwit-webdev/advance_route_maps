import 'dart:convert';
import 'package:http/http.dart' as http;

class WeatherService {
  /// Fetches current weather and determines if conditions are severe.
  /// Returns [true] for severe weather, [false] for clear/mild conditions.
  Future<bool> isSevereWeather({
    required double latitude,
    required double longitude,
    required String apiKey,
  }) async {
    final Uri url = Uri.parse(
      'https://api.openweathermap.org/data/2.5/weather?lat=$latitude&lon=$longitude&appid=$apiKey',
    );

    try {
      final response = await http.get(url);

      if (response.statusCode == 200) {
        final Map<String, dynamic> data = json.decode(response.body);
        
        // Safely check if the 'weather' array exists and is not empty
        if (data.containsKey('weather') && (data['weather'] as List).isNotEmpty) {
          final String mainCondition = data['weather'][0]['main'] as String;
          
          // Define what TerraMetrics considers a severe condition
          const List<String> severeConditions = [
            'Rain', 
            'Snow', 
            'Thunderstorm', 
            'Extreme'
          ];

          return severeConditions.contains(mainCondition);
        }
      }
      
      // If the API call fails or weather data is missing, fail safe.
      print('Weather API returned status code: ${response.statusCode}');
      return false;
      
    } catch (e) {
      // Catch network exceptions (e.g., no internet, timeout)
      print('Error fetching weather data: $e');
      return false;
    }
  }
}