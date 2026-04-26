import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'ui/main_dashboard.dart'; // Ensure this path matches your folder structure

Future<void> main() async {
  // Ensure Flutter engine is ready before loading files
  WidgetsFlutterBinding.ensureInitialized();
  
  // Load the secret keys securely from the .env file
  await dotenv.load(fileName: ".env");

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TerraMetrics',
      theme: ThemeData.dark(),
      debugShowCheckedModeBanner: false, // Hides the annoying debug banner
      
      // We safely inject the keys from the .env file into the dashboard
      home: MainDashboard(
        geminiApiKey: dotenv.env['GEMINI_API_KEY'] ?? '',
        orsApiKey: dotenv.env['ORS_API_KEY'] ?? '',
        weatherApiKey: dotenv.env['WEATHER_API_KEY'] ?? '',
      ),
    );
  }
}