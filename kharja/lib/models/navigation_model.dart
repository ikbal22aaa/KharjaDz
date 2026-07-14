import 'package:latlong2/latlong.dart';

enum TravelMode { driving, walking }

class NavigationStep {
  final String instruction;
  final double distanceMeters;
  final int durationSeconds;
  final LatLng startLocation;
  final LatLng endLocation;
  final String maneuver;
  final String? streetName;

  NavigationStep({
    required this.instruction,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.startLocation,
    required this.endLocation,
    required this.maneuver,
    this.streetName,
  });

  String get formattedDistance {
    if (distanceMeters < 1000) {
      return '${distanceMeters.round()} m';
    }
    return '${(distanceMeters / 1000).toStringAsFixed(1)} km';
  }

  String get formattedDuration {
    if (durationSeconds < 60) {
      return '${durationSeconds}s';
    }
    if (durationSeconds < 3600) {
      return '${(durationSeconds / 60).round()} min';
    }
    final hours = (durationSeconds / 3600).floor();
    final minutes = ((durationSeconds % 3600) / 60).round();
    return '${hours}h ${minutes}min';
  }
}

class NavigationRoute {
  final List<LatLng> points;
  final List<NavigationStep> steps;
  final double totalDistanceMeters;
  final int totalDurationSeconds;
  final TravelMode mode;

  NavigationRoute({
    required this.points,
    required this.steps,
    required this.totalDistanceMeters,
    required this.totalDurationSeconds,
    required this.mode,
  });

  String get formattedTotalDistance {
    if (totalDistanceMeters < 1000) {
      return '${totalDistanceMeters.round()} m';
    }
    return '${(totalDistanceMeters / 1000).toStringAsFixed(1)} km';
  }

  String get formattedTotalDuration {
    if (totalDurationSeconds < 60) {
      return '${totalDurationSeconds}s';
    }
    if (totalDurationSeconds < 3600) {
      return '${(totalDurationSeconds / 60).round()} min';
    }
    final hours = (totalDurationSeconds / 3600).floor();
    final minutes = ((totalDurationSeconds % 3600) / 60).round();
    return '${hours}h ${minutes}min';
  }
}
