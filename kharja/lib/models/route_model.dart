import 'package:latlong2/latlong.dart';

class RouteModel {
  final List<LatLng> points;
  final double distanceKm;
  final int durationMinutes;
  final DateTime createdAt;

  RouteModel({
    required this.points,
    required this.distanceKm,
    required this.durationMinutes,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'points': points.map((p) => {'lat': p.latitude, 'lng': p.longitude}).toList(),
      'distanceKm': distanceKm,
      'durationMinutes': durationMinutes,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  factory RouteModel.fromMap(Map<String, dynamic> map) {
    return RouteModel(
      points: (map['points'] as List)
          .map((p) => LatLng(p['lat'], p['lng']))
          .toList(),
      distanceKm: map['distanceKm'],
      durationMinutes: map['durationMinutes'],
      createdAt: DateTime.parse(map['createdAt']),
    );
  }
}
