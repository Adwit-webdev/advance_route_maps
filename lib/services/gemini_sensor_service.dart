import 'dart:convert';
import 'package:google_generative_ai/google_generative_ai.dart';

class GeminiSensorService {
  final String _apiKey;
  late final GenerativeModel _model;

  GeminiSensorService({required String apiKey}) : _apiKey = apiKey {
    _model = GenerativeModel(
      model: 'gemini-2.5-flash',
      apiKey: _apiKey,
      generationConfig: GenerationConfig(
        responseMimeType: 'application/json',
      ),
      systemInstruction: Content.system(
        'You are an infrastructure AI. Analyze this Z-axis accelerometer array. '
        'Return a JSON object: {"isHazard": true/false, "confidence": 0-100, "reason": "short explanation"}.'
      ),
    );
  }

  Future<Map<String, dynamic>> analyzeSensorData(List<double> zAxisData) async {
    try {
      final prompt = 'Z-axis data: ${zAxisData.join(", ")}';
      final content = [Content.text(prompt)];
      final response = await _model.generateContent(content);
      
      if (response.text != null) {
        return json.decode(response.text!);
      } else {
        throw Exception('No response mapped from Gemini');
      }
    } catch (e) {
      print('Error parsing Gemini response: $e');
      return {
        "isHazard": false,
        "confidence": 0,
        "reason": "Failed to analyze data: $e"
      };
    }
  }
}
