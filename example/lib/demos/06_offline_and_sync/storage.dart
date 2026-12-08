import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zenify/zenify.dart';

/// A production-ready [ZenStorage] adapter backed by [SharedPreferencesAsync].
///
/// This is a **reference implementation** you can copy into any project.
/// Zenify deliberately does not bundle platform packages as dependencies,
/// so you own this adapter — customise it as you see fit.
///
/// ## Features
/// - Uses modern [SharedPreferencesAsync] (no `getInstance()` cache staleness, multi-isolate safe)
/// - Key prefixing to avoid collisions with other SharedPreferences keys
/// - Opaque JSON encoding compatible with both `ZenQueryCache` and `ZenMutationQueue`
/// - Error-safe: storage failures never crash the app (asserts in debug mode)
/// - `clearAll()` to wipe only Zenify's keys, leaving your other prefs intact
///
/// ## Usage
/// ```dart
/// runApp(
///   ZenRootScope(
///     storage: SharedPreferencesStorage(),
///     child: const MyApp(),
///   ),
/// );
/// ```
class SharedPreferencesStorage implements ZenStorage {
  /// Prefix applied to all keys to avoid collisions with other app prefs.
  final String prefix;

  final SharedPreferencesAsync _prefs;

  SharedPreferencesStorage({
    this.prefix = 'zen_query_',
    SharedPreferencesAsync? prefs,
  }) : _prefs = prefs ?? SharedPreferencesAsync();

  String _key(String key) => '$prefix$key';

  @override
  Future<void> write(String key, Map<String, dynamic> json) async {
    try {
      await _prefs.setString(_key(key), jsonEncode(json));
    } catch (e, st) {
      assert(false, 'ZenStorage.write("$key") failed: $e\n$st');
    }
  }

  @override
  Future<Map<String, dynamic>?> read(String key) async {
    try {
      final raw = await _prefs.getString(_key(key));
      if (raw == null) return null;
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (e, st) {
      assert(false, 'ZenStorage.read("$key") failed: $e\n$st');
      await delete(key);
      return null;
    }
  }

  @override
  Future<void> delete(String key) async {
    try {
      await _prefs.remove(_key(key));
    } catch (e, st) {
      assert(false, 'ZenStorage.delete("$key") failed: $e\n$st');
    }
  }

  /// Removes all Zenify query keys from SharedPreferences.
  /// Does NOT touch any other keys in your app's preferences.
  Future<void> clearAll() async {
    final keys = await _prefs.getKeys();
    final toRemove = keys.where((k) => k.startsWith(prefix)).toList();
    for (final k in toRemove) {
      await _prefs.remove(k);
    }
  }
}
