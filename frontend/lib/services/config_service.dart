import 'package:get/get.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

class ConfigService extends GetxService {
  Future<String> getApiUrl() async {
    try {
      await dotenv.load(fileName: '.env');
      // Default tracks the host-mapped backend port (AGENTS.md: 5200).
      final apiUrl = dotenv.env['API_URL'] ?? 'http://localhost:5200';
      return apiUrl;
    } catch (e) {
      return 'http://localhost:5200';
    }
  }
}