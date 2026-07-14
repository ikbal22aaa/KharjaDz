import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import '../models/route_model.dart';

class RouteService {
  final Random _random = Random();

  LatLng generateRandomPoint(LatLng center, double radiusKm) {
    final double radiusMeters = radiusKm * 1000;
    final double latOffset = (_random.nextDouble() * 2 - 1) * (radiusMeters / 111320);
    final double lngOffset = (_random.nextDouble() * 2 - 1) *
        (radiusMeters / (111320 * cos(center.latitude * pi / 180)));

    return LatLng(
      center.latitude + latOffset,
      center.longitude + lngOffset,
    );
  }

  Future<RouteModel> generateRandomRoute(LatLng currentPosition, double radiusKm) async {
    final int waypointCount = 3 + _random.nextInt(4);
    final List<LatLng> waypoints = [];

    for (int i = 0; i < waypointCount; i++) {
      final point = generateRandomPoint(currentPosition, radiusKm);

      bool tooClose = false;
      for (final existing in [currentPosition, ...waypoints]) {
        if (const Distance().distance(point, existing) < 200) {
          tooClose = true;
          break;
        }
      }
      if (!tooClose) {
        waypoints.add(point);
      }
    }

    if (waypoints.isEmpty) {
      waypoints.add(generateRandomPoint(currentPosition, radiusKm));
    }

    final List<LatLng> allPoints = [currentPosition, ...waypoints];

    try {
      return await _getRouteFromOSRM(allPoints);
    } catch (e) {
      return _generateFallbackRoute(allPoints);
    }
  }

  Future<RouteModel> _getRouteFromOSRM(List<LatLng> points) async {
    final String coords = points.map((p) => '${p.longitude},${p.latitude}').join(';');
    final Uri url = Uri.parse(
      'https://router.project-osrm.org/route/v1/foot/$coords?overview=full&geometries=geojson&steps=true',
    );

    final response = await http.get(url).timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      throw Exception('OSRM API error: ${response.statusCode}');
    }

    final Map<String, dynamic> data = json.decode(response.body);

    if (data['code'] != 'Ok' || (data['routes'] as List).isEmpty) {
      throw Exception('No route found');
    }

    final route = data['routes'][0];
    final double distanceMeters = (route['distance'] as num).toDouble();
    final double durationSeconds = (route['duration'] as num).toDouble();

    final List<LatLng> routePoints = _extractRoutePoints(route['geometry']);

    if (routePoints.isEmpty) {
      throw Exception('No geometry in route');
    }

    return RouteModel(
      points: routePoints,
      distanceKm: distanceMeters / 1000,
      durationMinutes: (durationSeconds / 60).round(),
      createdAt: DateTime.now(),
    );
  }

  List<LatLng> _extractRoutePoints(dynamic geometry) {
    final List<LatLng> points = [];

    if (geometry is Map<String, dynamic>) {
      final String type = geometry['type'] ?? '';
      final dynamic coords = geometry['coordinates'];

      if (type == 'LineString' && coords is List) {
        for (final coord in coords) {
          if (coord is List && coord.length >= 2) {
            final double lng = (coord[0] as num).toDouble();
            final double lat = (coord[1] as num).toDouble();
            points.add(LatLng(lat, lng));
          }
        }
      }
    }

    return points;
  }

  RouteModel _generateFallbackRoute(List<LatLng> points) {
    double totalDistance = 0;
    for (int i = 0; i < points.length - 1; i++) {
      totalDistance += _calculateDistance(points[i], points[i + 1]);
    }

    final List<LatLng> interpolatedPoints = [];
    for (int i = 0; i < points.length - 1; i++) {
      interpolatedPoints.add(points[i]);
      final int segments = 10;
      for (int j = 1; j < segments; j++) {
        final double t = j / segments;
        interpolatedPoints.add(LatLng(
          points[i].latitude + t * (points[i + 1].latitude - points[i].latitude),
          points[i].longitude + t * (points[i + 1].longitude - points[i].longitude),
        ));
      }
    }
    interpolatedPoints.add(points.last);

    return RouteModel(
      points: interpolatedPoints,
      distanceKm: totalDistance,
      durationMinutes: (totalDistance / 5 * 60).round(),
      createdAt: DateTime.now(),
    );
  }

  double _calculateDistance(LatLng p1, LatLng p2) {
    const double R = 6371;
    final double dLat = (p2.latitude - p1.latitude) * pi / 180;
    final double dLng = (p2.longitude - p1.longitude) * pi / 180;
    final double a = sin(dLat / 2) * sin(dLat / 2) +
        cos(p1.latitude * pi / 180) *
            cos(p2.latitude * pi / 180) *
            sin(dLng / 2) *
            sin(dLng / 2);
    final double c = 2 * atan2(sqrt(a), sqrt(1 - a));
    return R * c;
  }
}
