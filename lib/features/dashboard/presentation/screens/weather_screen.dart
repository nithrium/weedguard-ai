import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/services/edge_proxy_client.dart';
import 'dashboard_screen.dart';

class WeatherScreen extends ConsumerStatefulWidget {
  final Map<String, dynamic>? initialData;
  const WeatherScreen({super.key, this.initialData});

  @override
  ConsumerState<WeatherScreen> createState() => _WeatherScreenState();
}

class _WeatherScreenState extends ConsumerState<WeatherScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _searchDebounce;
  bool _isLoading = false;
  String? _error;
  Map<String, dynamic>? _weatherData;
  List<Map<String, dynamic>> _suggestions = [];
  bool _showSuggestions = false;

  // Selected or active location
  String _currentCity = '';
  double _lat = 12.9716;
  double _lon = 77.5946;

  // Curated prominent agricultural and major Indian/world cities for instant suggestions
  final List<Map<String, dynamic>> _cityDirectory = [
    {'name': 'Bengaluru', 'state': 'Karnataka', 'country': 'India', 'lat': 12.9716, 'lon': 77.5946},
    {'name': 'Mysuru', 'state': 'Karnataka', 'country': 'India', 'lat': 12.2958, 'lon': 76.6394},
    {'name': 'Mandya', 'state': 'Karnataka', 'country': 'India', 'lat': 12.5244, 'lon': 76.8958},
    {'name': 'Hassan', 'state': 'Karnataka', 'country': 'India', 'lat': 13.0033, 'lon': 76.1004},
    {'name': 'Shivamogga', 'state': 'Karnataka', 'country': 'India', 'lat': 13.9299, 'lon': 75.5681},
    {'name': 'Hubballi', 'state': 'Karnataka', 'country': 'India', 'lat': 15.3647, 'lon': 75.1240},
    {'name': 'Belagavi', 'state': 'Karnataka', 'country': 'India', 'lat': 15.8497, 'lon': 74.4977},
    {'name': 'Tumakuru', 'state': 'Karnataka', 'country': 'India', 'lat': 13.3379, 'lon': 77.1010},
    {'name': 'Ballari', 'state': 'Karnataka', 'country': 'India', 'lat': 15.1394, 'lon': 76.9214},
    {'name': 'Kalaburagi', 'state': 'Karnataka', 'country': 'India', 'lat': 17.3297, 'lon': 76.8343},
    {'name': 'Hyderabad', 'state': 'Telangana', 'country': 'India', 'lat': 17.3850, 'lon': 78.4867},
    {'name': 'Chennai', 'state': 'Tamil Nadu', 'country': 'India', 'lat': 13.0827, 'lon': 80.2707},
    {'name': 'Coimbatore', 'state': 'Tamil Nadu', 'country': 'India', 'lat': 11.0168, 'lon': 76.9558},
    {'name': 'Pune', 'state': 'Maharashtra', 'country': 'India', 'lat': 18.5204, 'lon': 73.8567},
    {'name': 'Mumbai', 'state': 'Maharashtra', 'country': 'India', 'lat': 19.0760, 'lon': 72.8777},
    {'name': 'Nagpur', 'state': 'Maharashtra', 'country': 'India', 'lat': 21.1458, 'lon': 79.0882},
    {'name': 'Delhi', 'state': 'Delhi', 'country': 'India', 'lat': 28.6139, 'lon': 77.2090},
    {'name': 'Ludhiana', 'state': 'Punjab', 'country': 'India', 'lat': 30.9010, 'lon': 75.8573},
    {'name': 'Jaipur', 'state': 'Rajasthan', 'country': 'India', 'lat': 26.9124, 'lon': 75.7873},
    {'name': 'Indore', 'state': 'Madhya Pradesh', 'country': 'India', 'lat': 22.7196, 'lon': 75.8577},
    {'name': 'Ahmedabad', 'state': 'Gujarat', 'country': 'India', 'lat': 23.0225, 'lon': 72.5714},
    {'name': 'Kolkata', 'state': 'West Bengal', 'country': 'India', 'lat': 22.5726, 'lon': 88.3639},
  ];

  @override
  void initState() {
    super.initState();
    final prefetched = widget.initialData ?? ref.read(weatherProvider).valueOrNull;
    if (prefetched != null && prefetched.isNotEmpty && prefetched['is_fallback'] != true) {
      _weatherData = prefetched;
      _currentCity = prefetched['city'] as String? ?? '';
      _lat = (prefetched['lat'] as num?)?.toDouble() ?? _lat;
      _lon = (prefetched['lon'] as num?)?.toDouble() ?? _lon;
      _isLoading = false;
    } else {
      _fetchDeviceGpsLocation();
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSearchChanged(String query) {
    final q = query.trim().toLowerCase();
    _searchDebounce?.cancel();
    if (q.isEmpty) {
      setState(() {
        _suggestions = [];
        _showSuggestions = false;
      });
      return;
    }

    final matches = _cityDirectory.where((c) {
      final name = (c['name'] as String).toLowerCase();
      final state = (c['state'] as String).toLowerCase();
      return name.contains(q) || state.contains(q);
    }).toList();

    setState(() {
      _suggestions = matches;
      _showSuggestions = matches.isNotEmpty;
    });

    if (q.length >= 2) {
      _searchDebounce = Timer(const Duration(milliseconds: 350), () {
        _fetchLivePlaceSuggestions(q, matches);
      });
    }
  }

  Future<void> _fetchLivePlaceSuggestions(
    String query,
    List<Map<String, dynamic>> localMatches,
  ) async {
    try {
      final headers = await EdgeProxyClient.authHeaders();
      final res = await http
          .post(
            Uri.parse(EdgeProxyClient.weatherUrl),
            headers: headers,
            body: jsonEncode({
              'action': 'search',
              'q': query,
            }),
          )
          .timeout(const Duration(seconds: 5));

      if (res.statusCode != 200 || !mounted) return;
      if (_searchCtrl.text.trim().toLowerCase() != query) return;

      final decoded = jsonDecode(res.body);
      if (decoded is! List) return;

      final seen = <String>{
        for (final m in localMatches)
          '${(m['name'] as String).toLowerCase()}|${(m['state'] as String).toLowerCase()}',
      };
      final combined = <Map<String, dynamic>>[...localMatches];

      for (final raw in decoded) {
        if (raw is! Map<String, dynamic>) continue;
        final rawName = (raw['name'] as String?)?.trim() ?? '';
        final lat = (raw['lat'] as num?)?.toDouble();
        final lon = (raw['lon'] as num?)?.toDouble();
        if (rawName.isEmpty || lat == null || lon == null) continue;

        final cleanName = _cleanPlaceName(rawName);
        final state = (raw['state'] as String?)?.trim() ?? '';
        final country = (raw['country'] as String?)?.trim() ?? '';
        final key = '${cleanName.toLowerCase()}|${state.toLowerCase()}';
        if (!seen.add(key)) continue;

        combined.add({
          'name': cleanName,
          'state': state,
          'country': country,
          'lat': lat,
          'lon': lon,
        });
      }

      if (!mounted || _searchCtrl.text.trim().toLowerCase() != query) return;
      setState(() {
        _suggestions = combined;
        _showSuggestions = combined.isNotEmpty;
      });
    } catch (_) {
      // Keep local directory suggestions if offline or timed out
    }
  }

  String _cleanPlaceName(String raw) {
    var name = raw.trim();
    name = name
        .replaceAll('ī', 'i')
        .replaceAll('Ĩ', 'I')
        .replaceAll('ā', 'a')
        .replaceAll('Ā', 'A')
        .replaceAll('ū', 'u')
        .replaceAll('Ū', 'U');

    name = name
        .replaceAll(RegExp(r'\s+taluk\b', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s+district\b', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s+hobli\b', caseSensitive: false), '')
        .trim();

    return name.isNotEmpty ? name : raw;
  }

  Future<String> _resolveCityName(double lat, double lon, String? fallback) async {
    try {
      final headers = await EdgeProxyClient.authHeaders();
      final res = await http.post(
        Uri.parse(EdgeProxyClient.weatherUrl),
        headers: headers,
        body: jsonEncode({
          'action': 'reverse',
          'lat': lat,
          'lon': lon,
        }),
      );
      final body = res.body;

      final list = jsonDecode(body) as List?;
      if (list != null && list.isNotEmpty) {
        final first = list.first as Map<String, dynamic>?;
        final name = first?['name'] as String?;
        if (name != null && name.trim().isNotEmpty) {
          return _cleanPlaceName(name);
        }
      }
    } catch (_) {}
    return fallback != null ? _cleanPlaceName(fallback) : AppLocalizations.of(context).get('your_location');
  }

  Future<void> _fetchWeatherForCoords(double lat, double lon, {String? cityName}) async {
    setState(() {
      _isLoading = true;
      _error = null;
      _showSuggestions = false;
    });

    try {
      final headers = await EdgeProxyClient.authHeaders();
      final needsReverse = cityName == null || cityName.isEmpty;
      final res = await http
          .post(
            Uri.parse(EdgeProxyClient.weatherUrl),
            headers: headers,
            body: jsonEncode({
              'action': needsReverse ? 'current_and_reverse' : 'current',
              'lat': lat,
              'lon': lon,
            }),
          )
          .timeout(const Duration(seconds: 10));

      final decoded = jsonDecode(res.body) as Map<String, dynamic>;
      final json = needsReverse
          ? ((decoded['weather'] as Map<String, dynamic>?) ?? decoded)
          : decoded;
      if (json['cod'] != 200 && json['cod'] != '200') {
        throw Exception(json['message'] ?? 'Unable to fetch weather');
      }

      final main = json['main'] as Map<String, dynamic>?;
      final wind = json['wind'] as Map<String, dynamic>?;
      final weatherList = json['weather'] as List?;
      final weather = weatherList != null && weatherList.isNotEmpty
          ? weatherList.first as Map<String, dynamic>?
          : null;
      final clouds = json['clouds'] as Map<String, dynamic>?;
      final sys = json['sys'] as Map<String, dynamic>?;

      String resolvedCity = cityName ?? '';
      if (resolvedCity.isEmpty) {
        final geoList = decoded['reverse'] as List?;
        String? reverseName;
        if (geoList != null && geoList.isNotEmpty) {
          final first = geoList.first as Map<String, dynamic>?;
          final name = first?['name'] as String?;
          if (name != null && name.trim().isNotEmpty) {
            reverseName = _cleanPlaceName(name);
          }
        }
        resolvedCity = reverseName ??
            (json['name'] != null
                ? _cleanPlaceName(json['name'] as String)
                : AppLocalizations.of(context).get('your_location'));
      }

      if (!mounted) return;
      setState(() {
        _lat = lat;
        _lon = lon;
        _currentCity = resolvedCity;
        _weatherData = {
          'temp': main?['temp'],
          'feels_like': main?['feels_like'],
          'temp_min': main?['temp_min'],
          'temp_max': main?['temp_max'],
          'humidity': main?['humidity'],
          'pressure': main?['pressure'],
          'wind_speed': wind?['speed'],
          'wind_deg': wind?['deg'],
          'desc': weather?['description'],
          'main': weather?['main'],
          'icon': weather?['icon'],
          'clouds': clouds?['all'],
          'city': resolvedCity,
          'country': sys?['country'],
        };
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = AppLocalizations.of(context).weatherLoadError;
      });
    }
  }

  Future<void> _fetchWeatherByCityName(String cityName) async {
    setState(() {
      _isLoading = true;
      _error = null;
      _showSuggestions = false;
    });

    try {
      final headers = await EdgeProxyClient.authHeaders();
      final res = await http.post(
        Uri.parse(EdgeProxyClient.weatherUrl),
        headers: headers,
        body: jsonEncode({
          'action': 'city',
          'q': cityName,
        }),
      );
      final body = res.body;

      final json = jsonDecode(body) as Map<String, dynamic>;
      if (json['cod'] != 200 && json['cod'] != '200') {
        throw Exception(json['message'] ?? 'City not found');
      }

      final coord = json['coord'] as Map<String, dynamic>?;
      final main = json['main'] as Map<String, dynamic>?;
      final wind = json['wind'] as Map<String, dynamic>?;
      final weatherList = json['weather'] as List?;
      final weather = weatherList != null && weatherList.isNotEmpty
          ? weatherList.first as Map<String, dynamic>?
          : null;
      final clouds = json['clouds'] as Map<String, dynamic>?;
      final sys = json['sys'] as Map<String, dynamic>?;

      if (!mounted) return;
      setState(() {
        _currentCity = json['name'] as String? ?? cityName;
        _lat = (coord?['lat'] as num?)?.toDouble() ?? _lat;
        _lon = (coord?['lon'] as num?)?.toDouble() ?? _lon;
        _weatherData = {
          'temp': main?['temp'],
          'feels_like': main?['feels_like'],
          'temp_min': main?['temp_min'],
          'temp_max': main?['temp_max'],
          'humidity': main?['humidity'],
          'pressure': main?['pressure'],
          'wind_speed': wind?['speed'],
          'wind_deg': wind?['deg'],
          'desc': weather?['description'],
          'main': weather?['main'],
          'icon': weather?['icon'],
          'clouds': clouds?['all'],
          'city': json['name'] ?? cityName,
          'country': sys?['country'],
        };
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = AppLocalizations.of(context).locationNotFound;
      });
    }
  }

  Future<void> _fetchDeviceGpsLocation() async {
    setState(() {
      _isLoading = true;
      _error = null;
      _showSuggestions = false;
    });

    try {
      LocationPermission perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }

      double? targetLat;
      double? targetLon;
      if (perm == LocationPermission.whileInUse || perm == LocationPermission.always) {
        Position? lastPos;
        try {
          lastPos = await Geolocator.getLastKnownPosition();
        } catch (_) {}

        final isFreshLastPos = lastPos != null &&
            DateTime.now().difference(lastPos.timestamp).inMinutes < 10;

        if (isFreshLastPos) {
          targetLat = lastPos.latitude;
          targetLon = lastPos.longitude;
        } else {
          try {
            final pos = await Geolocator.getCurrentPosition(
              desiredAccuracy: LocationAccuracy.low,
              timeLimit: const Duration(seconds: 6),
            );
            targetLat = pos.latitude;
            targetLon = pos.longitude;
          } catch (_) {
            if (lastPos != null) {
              targetLat = lastPos.latitude;
              targetLon = lastPos.longitude;
            }
          }
        }
      }

      final prefs = await SharedPreferences.getInstance();
      if (targetLat != null && targetLon != null) {
        await prefs.setDouble('last_real_lat', targetLat);
        await prefs.setDouble('last_real_lon', targetLon);
      } else {
        targetLat = prefs.getDouble('last_real_lat') ?? _lat;
        targetLon = prefs.getDouble('last_real_lon') ?? _lon;
      }

      if (!mounted) return;
      _searchCtrl.clear();
      await _fetchWeatherForCoords(targetLat, targetLon);
    } catch (_) {
      if (!mounted) return;
      // Fallback to active coordinates
      await _fetchWeatherForCoords(_lat, _lon, cityName: _currentCity);
    }
  }

  /// Spraying Advisory Logic based on agricultural temperature, wind, and humidity
  Map<String, dynamic> _calculateSprayAdvisory(BuildContext context, double temp, double windSpeed, double humidity, String condition) {
    final l10n = AppLocalizations.of(context);
    final condLower = condition.toLowerCase();
    final isRaining = condLower.contains('rain') || condLower.contains('drizzle') || condLower.contains('thunderstorm');

    if (isRaining) {
      return {
        'status': l10n.get('spray_status_do_not'),
        'isGood': false,
        'badgeColor': const Color(0xFFC62828),
        'bgColor': const Color(0xFFFFEBEE),
        'title': l10n.get('spray_title_rain'),
        'advice': l10n.get('spray_advice_rain'),
        'bestTime': l10n.get('spray_time_rain'),
      };
    }

    if (temp > 32) {
      return {
        'status': l10n.get('spray_status_not_rec'),
        'isGood': false,
        'badgeColor': const Color(0xFFE65100),
        'bgColor': const Color(0xFFFFF3E0),
        'title': l10n.get('spray_title_high_temp'),
        'advice': l10n.get('spray_advice_high_temp'),
        'bestTime': l10n.get('spray_time_high_temp'),
      };
    }

    if (temp < 15) {
      return {
        'status': l10n.get('spray_status_poor'),
        'isGood': false,
        'badgeColor': const Color(0xFFF57F17),
        'bgColor': const Color(0xFFFFFDE7),
        'title': l10n.get('spray_title_low_temp'),
        'advice': l10n.get('spray_advice_low_temp'),
        'bestTime': l10n.get('spray_time_low_temp'),
      };
    }

    if (windSpeed > 4.5) {
      return {
        'status': l10n.get('spray_status_drift'),
        'isGood': false,
        'badgeColor': const Color(0xFFD84315),
        'bgColor': const Color(0xFFFBE9E7),
        'title': '${l10n.get('spray_title_high_wind')} (${windSpeed.toStringAsFixed(1)} m/s)',
        'advice': l10n.get('spray_advice_high_wind'),
        'bestTime': l10n.get('spray_time_high_wind'),
      };
    }

    if (humidity < 40) {
      return {
        'status': l10n.get('spray_status_moderate'),
        'isGood': true,
        'badgeColor': const Color(0xFFF57F17),
        'bgColor': const Color(0xFFFFFDE7),
        'title': l10n.get('spray_title_low_humidity'),
        'advice': l10n.get('spray_advice_low_humidity'),
        'bestTime': l10n.get('spray_time_low_humidity'),
      };
    }

    // Optimal conditions
    return {
      'status': l10n.get('spray_status_excellent'),
      'isGood': true,
      'badgeColor': const Color(0xFF2E7D32),
      'bgColor': const Color(0xFFE8F5E9),
      'title': l10n.get('spray_title_optimal'),
      'advice': l10n.get('spray_advice_optimal'),
      'bestTime': l10n.get('spray_time_optimal'),
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final liveWeather = ref.watch(weatherProvider).valueOrNull;
    final activeData = _weatherData ?? liveWeather;
    final effectiveCity = _currentCity.isNotEmpty ? _currentCity : (activeData?['city'] as String? ?? '');

    final temp = (activeData?['temp'] as num?)?.toDouble() ?? 26.0;
    final wind = (activeData?['wind_speed'] as num?)?.toDouble() ?? 2.2;
    final humidity = (activeData?['humidity'] as num?)?.toDouble() ?? 62.0;
    final condition = (activeData?['main'] as String?) ?? 'Clear';
    final desc = (activeData?['desc'] as String?) ?? 'clear sky';
    final advisory = _calculateSprayAdvisory(context, temp, wind, humidity, condition);

    return Scaffold(
      backgroundColor: const Color(0xFFF3F7F4),
      appBar: AppBar(
        backgroundColor: const Color(0xFF14422C),
        foregroundColor: Colors.white,
        elevation: 0,
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF123D28), Color(0xFF1F5D3F)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
        ),
        title: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.94),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Image.asset('assets/images/ar_spray_window.png', fit: BoxFit.contain, filterQuality: FilterQuality.high),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                AppLocalizations.of(context).weatherSprayAdvisory,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17.5, letterSpacing: 0.1),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => context.pop(),
        ),
      ),
      body: Stack(
        children: [
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 80, 16, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_error != null) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFEBEE),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFFFCDD2)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.error_outline, color: Color(0xFFC62828), size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _error!,
                            style: const TextStyle(color: Color(0xFFC62828), fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // ── Weather Overview Card ─────────────────────────────────────────
                _buildWeatherCard(context, temp, desc, condition, wind, humidity, effectiveCity),
                const SizedBox(height: 20),

                // ── Herbicide Spray Advisory Card ─────────────────────────────────
                _buildSprayAdvisoryCard(context, advisory, temp, wind, humidity),
                const SizedBox(height: 20),

                // ── Spraying Guidelines & Best Practices ──────────────────────────
                _buildBestPracticesCard(context),
              ],
            ),
          ),

          // ── Search & GPS Bar Fixed at Top ───────────────────────────────────
          Positioned(
            top: 12,
            left: 16,
            right: 16,
            child: Column(
              children: [
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.08),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(left: 14),
                        child: Icon(Icons.search_rounded, color: Color(0xFF2D6A4F), size: 22),
                      ),
                      Expanded(
                        child: TextField(
                          controller: _searchCtrl,
                          onChanged: _onSearchChanged,
                          onSubmitted: (v) {
                            if (v.trim().isNotEmpty) {
                              _fetchWeatherByCityName(v.trim());
                            }
                          },
                          decoration: InputDecoration(
                            hintText: l10n.searchCityHint,
                            hintStyle: const TextStyle(fontSize: 14, color: Color(0xFF9E9E9E)),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                          ),
                        ),
                      ),
                      if (_searchCtrl.text.isNotEmpty)
                        IconButton(
                          icon: const Icon(Icons.close_rounded, size: 20, color: Color(0xFF757575)),
                          onPressed: () {
                            _searchCtrl.clear();
                            _onSearchChanged('');
                          },
                        ),
                      Container(
                        height: 28,
                        width: 1,
                        color: const Color(0xFFE0E0E0),
                      ),
                      IconButton(
                        tooltip: l10n.gpsTooltip,
                        icon: const Icon(Icons.my_location_rounded, color: Color(0xFF2D6A4F), size: 22),
                        onPressed: _fetchDeviceGpsLocation,
                      ),
                    ],
                  ),
                ),

                // ── Instant Suggestions Dropdown ──────────────────────────────
                if (_showSuggestions && _suggestions.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 6),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFD8F3DC)),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.10),
                          blurRadius: 14,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    constraints: const BoxConstraints(maxHeight: 240),
                    child: ListView.separated(
                      padding: EdgeInsets.zero,
                      shrinkWrap: true,
                      itemCount: _suggestions.length,
                      separatorBuilder: (_, __) => const Divider(height: 1, color: Color(0xFFF0F4F0)),
                      itemBuilder: (context, i) {
                        final item = _suggestions[i];
                        final name = item['name'] as String;
                        final state = item['state'] as String;
                        final lat = item['lat'] as double;
                        final lon = item['lon'] as double;

                        return ListTile(
                          dense: true,
                          leading: Container(
                            width: 32,
                            height: 32,
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEAF7EC),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Image.asset('assets/images/add_field_loc_input.png', fit: BoxFit.contain, filterQuality: FilterQuality.high),
                          ),
                          title: Text(
                            name,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: Color(0xFF1B4332)),
                          ),
                          subtitle: Text(
                            '$state${state.isNotEmpty && (item['country'] as String? ?? '').isNotEmpty ? ', ' : ''}${item['country'] ?? 'India'}',
                            style: const TextStyle(fontSize: 11.5, color: Color(0xFF6B8F71)),
                          ),
                          onTap: () {
                            _searchCtrl.text = name;
                            _fetchWeatherForCoords(lat, lon, cityName: name);
                          },
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),

          if (_isLoading)
            Positioned.fill(
              child: Container(
                color: Colors.white.withOpacity(0.4),
                child: const Center(
                  child: CircularProgressIndicator(color: Color(0xFF2D6A4F)),
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _weatherIconAsset(String condition) {
    final lower = condition.toLowerCase();
    if (lower.contains('rain') || lower.contains('drizzle') || lower.contains('thunderstorm')) {
      return 'assets/images/wx_rainy.png';
    }
    if (lower.contains('cloud') || lower.contains('mist') || lower.contains('haze') || lower.contains('fog')) {
      return 'assets/images/wx_partly_cloudy.png';
    }
    return 'assets/images/wx_sunny.png';
  }

  List<Color> _weatherGradient(String condition) {
    final lower = condition.toLowerCase();
    if (lower.contains('rain') || lower.contains('drizzle') || lower.contains('thunderstorm')) {
      return const [Color(0xFF1B3A4B), Color(0xFF274C5E), Color(0xFF3A6B7E)];
    }
    if (lower.contains('cloud') || lower.contains('mist') || lower.contains('haze')) {
      return const [Color(0xFF1A4338), Color(0xFF2B6150), Color(0xFF3E7E69)];
    }
    return const [Color(0xFF14422C), Color(0xFF236647), Color(0xFF34875E)];
  }

  int _computeViabilityPercent(double temp, double wind, double humidity, String condition) {
    final c = condition.toLowerCase();
    if (c.contains('rain') || c.contains('drizzle') || c.contains('thunderstorm')) return 15;
    int score = 100;
    if (wind > 4.0) score -= 45;
    else if (wind > 2.8) score -= 18;
    if (temp > 34) score -= 35;
    else if (temp > 30) score -= 15;
    else if (temp < 12) score -= 20;
    if (humidity < 40) score -= 20;
    else if (humidity > 85) score -= 15;
    return score.clamp(10, 98);
  }

  Widget _buildWeatherCard(BuildContext context, double temp, String desc, String condition, double wind, double humidity, [String? cityName]) {
    final l10n = AppLocalizations.of(context);
    final displayName = (cityName != null && cityName.isNotEmpty)
        ? cityName
        : (_currentCity.isNotEmpty ? _currentCity : l10n.currentLocation);
    final translatedCond = l10n.translateWeatherCondition(condition);
    final translatedDesc = l10n.translateWeatherDescription(desc);
    final weatherAsset = _weatherIconAsset(condition);

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: _weatherGradient(condition),
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF14422C).withValues(alpha: 0.28),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.location_on_rounded, color: Color(0xFFA8E6C3), size: 16),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  displayName,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: -0.2,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
                ),
                child: Text(
                  translatedCond,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${temp.round()}°C',
                      style: const TextStyle(
                        fontSize: 54,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                        height: 1,
                        letterSpacing: -1.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      translatedDesc.toUpperCase(),
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFFD2FBE2),
                        letterSpacing: 0.8,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${l10n.feelsLike} ${((_weatherData?['feels_like'] as num?)?.toDouble() ?? temp).round()}°C',
                      style: const TextStyle(fontSize: 13.5, color: Colors.white, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              Container(
                width: 98,
                height: 98,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.94),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.20),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Image.asset(weatherAsset, fit: BoxFit.contain, filterQuality: FilterQuality.high),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildWeatherMiniStat('assets/images/wx_humidity.png', l10n.humidity, '${humidity.round()}%'),
                _buildWeatherDivider(),
                _buildWeatherMiniStat('assets/images/wx_wind.png', l10n.windSpeed, '${wind.toStringAsFixed(1)} m/s'),
                _buildWeatherDivider(),
                _buildWeatherMiniStat('assets/images/wx_pressure.png', l10n.pressure, '${_weatherData?['pressure'] ?? 1012} hPa'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWeatherDivider() {
    return Container(height: 32, width: 1, color: Colors.white24);
  }

  Widget _buildWeatherMiniStat(String iconAsset, String label, String value) {
    return Column(
      children: [
        Container(
          width: 36,
          height: 36,
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.94),
            shape: BoxShape.circle,
          ),
          child: Image.asset(iconAsset, fit: BoxFit.contain, filterQuality: FilterQuality.high),
        ),
        const SizedBox(height: 6),
        Text(label, style: const TextStyle(fontSize: 11.5, color: Colors.white, fontWeight: FontWeight.w600)),
        const SizedBox(height: 2),
        Text(value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: Colors.white)),
      ],
    );
  }

  Widget _buildSprayAdvisoryCard(BuildContext context, Map<String, dynamic> advisory, double temp, double wind, double humidity) {
    final l10n = AppLocalizations.of(context);
    final badgeColor = advisory['badgeColor'] as Color;
    final bgColor = advisory['bgColor'] as Color;
    final isGood = advisory['isGood'] as bool;
    final condition = (_weatherData?['main'] as String?) ?? 'Clear';
    final score = _computeViabilityPercent(temp, wind, humidity, condition);

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: badgeColor.withValues(alpha: 0.28), width: 1.4),
        boxShadow: [
          BoxShadow(
            color: badgeColor.withValues(alpha: 0.08),
            blurRadius: 16,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(7, 5, 11, 5),
                decoration: BoxDecoration(
                  color: bgColor,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: badgeColor.withValues(alpha: 0.3)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Image.asset(
                      isGood ? 'assets/images/ar_healthy_shield.png' : 'assets/images/ar_spray_window.png',
                      width: 18,
                      height: 18,
                      fit: BoxFit.contain,
                      filterQuality: FilterQuality.high,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      advisory['status'],
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: badgeColor,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Container(
                width: 46,
                height: 46,
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: const Color(0xFFB7DFBF), width: 1.2),
                ),
                child: Image.asset('assets/images/wx_sprayer.png', fit: BoxFit.contain, filterQuality: FilterQuality.high),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            advisory['title'],
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0E2412),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            advisory['advice'],
            style: const TextStyle(
              fontSize: 14,
              color: Color(0xFF233E2C),
              fontWeight: FontWeight.w500,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 14),
          // Spray Viability Meter
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FBF8),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE3EFE5)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Spray Viability Score',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF1E3A26)),
                    ),
                    Text(
                      '$score%',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: badgeColor),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: score / 100.0,
                    minHeight: 7,
                    backgroundColor: const Color(0xFFE6EEE7),
                    valueColor: AlwaysStoppedAnimation<Color>(badgeColor),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFFF0F9F2), Color(0xFFF8FCF9)],
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFCDE9D4)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFCDE9D4)),
                  ),
                  child: Image.asset('assets/images/ar_spray_window.png', fit: BoxFit.contain, filterQuality: FilterQuality.high),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.recommendedSprayWindow,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF14422C),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        advisory['bestTime'],
                        style: const TextStyle(fontSize: 13, color: Color(0xFF132A18), height: 1.35, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBestPracticesCard(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE0ECE2)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF14422C).withValues(alpha: 0.05),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF8E1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFFFE082)),
                ),
                child: Image.asset('assets/images/farming_tip_bulb.png', fit: BoxFit.contain, filterQuality: FilterQuality.high),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l10n.agronomySprayRules,
                  style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: Color(0xFF132A18)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _buildBulletItem(
            'assets/images/wx_sunny.png',
            const Color(0xFFFFF8E1),
            l10n.sprayRuleTempTitle,
            l10n.sprayRuleTempDesc,
          ),
          const SizedBox(height: 10),
          _buildBulletItem(
            'assets/images/wx_wind.png',
            const Color(0xFFE0F7FA),
            l10n.sprayRuleWindTitle,
            l10n.sprayRuleWindDesc,
          ),
          const SizedBox(height: 10),
          _buildBulletItem(
            'assets/images/wx_humidity.png',
            const Color(0xFFE3F2FD),
            l10n.sprayRuleMoistureTitle,
            l10n.sprayRuleMoistureDesc,
          ),
        ],
      ),
    );
  }

  Widget _buildBulletItem(String iconAsset, Color tint, String title, String desc) {
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: const Color(0xFFFAFDFB),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE8F0EA)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: const Color(0xFFDCE8DF)),
            ),
            child: Image.asset(iconAsset, fit: BoxFit.contain, filterQuality: FilterQuality.high),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Color(0xFF132A18)),
                ),
                const SizedBox(height: 3),
                Text(
                  desc,
                  style: const TextStyle(fontSize: 12.5, color: Color(0xFF2E4736), height: 1.4, fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
