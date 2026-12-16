import 'package:supabase_flutter/supabase_flutter.dart';
import '../constants/app_constants.dart';

/// Shared helper for calling Supabase Edge Functions (`weather`, `groq-proxy`)
/// using the active user's JWT so third-party API keys stay strictly on the server.
class EdgeProxyClient {
  EdgeProxyClient._();

  static String get weatherUrl => '${AppConstants.supabaseUrl}/functions/v1/weather';
  static String get groqProxyUrl => '${AppConstants.supabaseUrl}/functions/v1/groq-proxy';

  static Future<Map<String, String>> authHeaders() async {
    String? token;
    try {
      final auth = Supabase.instance.client.auth;
      var session = auth.currentSession;
      if (session != null) {
        final expiresAt = session.expiresAt;
        final isExpiringSoon = expiresAt != null &&
            DateTime.fromMillisecondsSinceEpoch(expiresAt * 1000)
                .isBefore(DateTime.now().add(const Duration(seconds: 60)));
        if (session.isExpired || isExpiringSoon) {
          try {
            final refreshed = await auth.refreshSession();
            session = refreshed.session ?? session;
          } catch (_) {
            // Keep existing session if offline/refresh fails
          }
        }
        token = session?.accessToken;
      }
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
