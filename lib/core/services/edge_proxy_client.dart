import 'package:supabase_flutter/supabase_flutter.dart';
import '../constants/app_constants.dart';

/// Shared helper for calling Supabase Edge Functions (`weather`, `groq-proxy`)
/// using the active user's JWT so third-party API keys stay strictly on the server.
class EdgeProxyClient {
  EdgeProxyClient._();

  static String get weatherUrl => '${AppConstants.supabaseUrl}/functions/v1/weather';
  static String get groqProxyUrl => '${AppConstants.supabaseUrl}/functions/v1/groq-proxy';

  static Map<String, String> authHeaders() {
    String? token;
    try {
      token = Supabase.instance.client.auth.currentSession?.accessToken;
    } catch (_) {
      // Supabase may not be initialized in unit tests
    }
    return {
      'Content-Type': 'application/json',
      'apikey': AppConstants.supabaseAnonKey,
      'Authorization': 'Bearer ${(token != null && token.isNotEmpty) ? token : AppConstants.supabaseAnonKey}',
    };
  }
}
