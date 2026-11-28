import 'package:supabase_flutter/supabase_flutter.dart';

/// Supabase compartido con Pokke, pero con tablas namespaced exclusivamente Oxyy.
class OxyyBackend {
  OxyyBackend._();
  static const projectUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://llkatqhbganntyhppchl.supabase.co',
  );
  static const publishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: 'sb_publishable_Afmf4tdJtcBErimeAN6abg_ZtbGKInb',
  );

  static Future<void> initialize() async {
    await Supabase.initialize(url: projectUrl, publishableKey: publishableKey);
  }

  static SupabaseClient get client => Supabase.instance.client;
  static User? get user => client.auth.currentUser;
  static String? get userId => user?.id;
}
