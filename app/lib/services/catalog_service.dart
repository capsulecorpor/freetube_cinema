import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/movie.dart';

class CatalogService {
  // Replace with the ApiEndpoint output from `sam deploy`
  static const String apiEndpoint =
      'https://YOUR_API_ID.execute-api.us-east-1.amazonaws.com/movies';

  static const String _cacheKey = 'freetube_catalog_cache_v1';
  static const String _watchlistKey = 'freetube_watchlist_v1';
  static const int _oneHourMs = 60 * 60 * 1000;

  Future<CatalogData> loadCatalog({bool forceRefresh = false}) async {
    final prefs = await SharedPreferences.getInstance();

    if (!forceRefresh) {
      final cachedRaw = prefs.getString(_cacheKey);
      if (cachedRaw != null) {
        final cached = CatalogData.fromJson(jsonDecode(cachedRaw));
        final ageMs = DateTime.now().millisecondsSinceEpoch - cached.updatedAt;
        if (ageMs < _oneHourMs) {
          return cached;
        }
      }
    }

    final uri = Uri.parse(forceRefresh ? '$apiEndpoint?force=true' : apiEndpoint);
    final res = await http.get(uri).timeout(const Duration(seconds: 15));

    if (res.statusCode != 200) {
      throw Exception('Backend returned HTTP ${res.statusCode}');
    }

    await prefs.setString(_cacheKey, res.body);
    return CatalogData.fromJson(jsonDecode(res.body));
  }

  Future<Set<String>> loadWatchlist() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_watchlistKey) ?? const []).toSet();
  }

  Future<void> saveWatchlist(Set<String> ids) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_watchlistKey, ids.toList());
  }
}