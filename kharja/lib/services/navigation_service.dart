import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:http/http.dart' as http;
import '../models/navigation_model.dart';

class NavigationService {
  StreamSubscription<Position>? _positionSubscription;
  final _positionController = StreamController<Position>.broadcast();
  NavigationRoute? _currentRoute;
  int _currentStepIndex = 0;

  static const double _offRouteThresholdMeters = 50;
  static const double _stepAdvanceThresholdMeters = 30;

  Stream<Position> get positionStream => _positionController.stream;

  void dispose() {
    _positionSubscription?.cancel();
    _positionController.close();
  }

  Future<NavigationRoute> getDirections({
    required LatLng origin,
    required LatLng destination,
    required TravelMode mode,
  }) async {
    final String profile = mode == TravelMode.driving ? 'driving' : 'foot';
    final String coords =
        '${origin.longitude},${origin.latitude};${destination.longitude},${destination.latitude}';

    final Uri url = Uri.parse(
      'https://router.project-osrm.org/route/v1/$profile/$coords?overview=full&geometries=geojson&steps=true',
    );

    final response = await http.get(url).timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      throw Exception('OSRM API error: ${response.statusCode}');
    }

    final Map<String, dynamic> data = json.decode(response.body);

    if (data['code'] != 'Ok' || (data['routes'] as List).isEmpty) {
      throw Exception('Aucun itinéraire trouvé');
    }

    final route = data['routes'][0];
    final double totalDistance = (route['distance'] as num).toDouble();
    final double totalDuration = (route['duration'] as num).toDouble();

    final List<LatLng> routePoints = _extractRoutePoints(route['geometry']);
    final List<NavigationStep> steps = _extractSteps(route['legs'][0]['steps']);

    _currentRoute = NavigationRoute(
      points: routePoints,
      steps: steps,
      totalDistanceMeters: totalDistance,
      totalDurationSeconds: totalDuration.round(),
      mode: mode,
    );
    _currentStepIndex = 0;

    return _currentRoute!;
  }

  NavigationRoute? get currentRoute => _currentRoute;
  int get currentStepIndex => _currentStepIndex;

  NavigationStep? get currentStep {
    if (_currentRoute == null || _currentStepIndex >= _currentRoute!.steps.length) {
      return null;
    }
    return _currentRoute!.steps[_currentStepIndex];
  }

  void startTracking() {
    _positionSubscription?.cancel();
    _positionSubscription = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 5,
      ),
    ).listen((position) {
      _positionController.add(position);
      _updateStepIndex(LatLng(position.latitude, position.longitude));
    });
  }

  void stopTracking() {
    _positionSubscription?.cancel();
    _positionSubscription = null;
  }

  bool isOffRoute(LatLng currentPosition) {
    if (_currentRoute == null || _currentRoute!.points.isEmpty) return false;

    double minDistance = double.infinity;
    for (final point in _currentRoute!.points) {
      final distance = const Distance().distance(
        currentPosition,
        point,
      );
      if (distance < minDistance) {
        minDistance = distance;
      }
    }

    return minDistance > _offRouteThresholdMeters;
  }

  void _updateStepIndex(LatLng currentPosition) {
    if (_currentRoute == null || _currentStepIndex >= _currentRoute!.steps.length - 1) {
      return;
    }

    final nextStep = _currentRoute!.steps[_currentStepIndex + 1];
    final distance = const Distance().distance(
      currentPosition,
      nextStep.endLocation,
    );

    if (distance < _stepAdvanceThresholdMeters) {
      _currentStepIndex++;
    }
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

  List<NavigationStep> _extractSteps(dynamic stepsData) {
    final List<NavigationStep> steps = [];

    if (stepsData is List) {
      for (final stepData in stepsData) {
        final modifier = stepData['maneuver']?['modifier'] ?? '';
        final type = stepData['maneuver']?['type'] ?? '';
        final name = stepData['name'] ?? '';

        final startCoords = stepData['maneuver']?['location'];
        final endCoords = stepData['geometry'] != null
            ? _getLastCoordinate(stepData['geometry'])
            : startCoords;

        LatLng startLocation = const LatLng(0, 0);
        LatLng endLocation = const LatLng(0, 0);

        if (startCoords is List && startCoords.length >= 2) {
          startLocation = LatLng(
            (startCoords[1] as num).toDouble(),
            (startCoords[0] as num).toDouble(),
          );
        }

        if (endCoords is List && endCoords.length >= 2) {
          endLocation = LatLng(
            (endCoords[1] as num).toDouble(),
            (endCoords[0] as num).toDouble(),
          );
        }

        steps.add(NavigationStep(
          instruction: _buildInstruction(type, modifier, name),
          distanceMeters: (stepData['distance'] as num).toDouble(),
          durationSeconds: (stepData['duration'] as num).round(),
          startLocation: startLocation,
          endLocation: endLocation,
          maneuver: '$type $modifier'.trim(),
          streetName: name.isNotEmpty ? name : null,
        ));
      }
    }

    return steps;
  }

  dynamic _getLastCoordinate(dynamic geometry) {
    if (geometry is Map<String, dynamic>) {
      final coords = geometry['coordinates'];
      if (coords is List && coords.isNotEmpty) {
        return coords.last;
      }
    }
    return null;
  }

  String _buildInstruction(String type, String modifier, String name) {
    final streetInfo = name.isNotEmpty ? ' sur $name' : '';

    switch (type) {
      case 'depart':
        return 'Débuter$streetInfo';
      case 'arrive':
        return 'Arrivée à destination';
      case 'turn':
        return _getTurnInstruction(modifier, streetInfo);
      case 'new name':
        return 'Continuer$streetInfo';
      case 'merge':
        return 'Fusionner$streetInfo';
      case 'on ramp':
        return 'Prendre la bretelle$streetInfo';
      case 'off ramp':
        return 'Sortir de la bretelle$streetInfo';
      case 'fork':
        return _getForkInstruction(modifier, streetInfo);
      case 'roundabout':
        return 'Prendre le rond-point$streetInfo';
      case 'rotary':
        return 'Prendre le giratoire$streetInfo';
      case 'exit roundabout':
      case 'exit rotary':
        return 'Sortir du rond-point$streetInfo';
      case 'continue':
        return 'Continuer$streetInfo';
      default:
        return 'Continuer$streetInfo';
    }
  }

  String _getTurnInstruction(String modifier, String streetInfo) {
    switch (modifier) {
      case 'left':
        return 'Tourner à gauche$streetInfo';
      case 'right':
        return 'Tourner à droite$streetInfo';
      case 'slight left':
        return 'Légèrement à gauche$streetInfo';
      case 'slight right':
        return 'Légèrement à droite$streetInfo';
      case 'sharp left':
        return 'Virage serré à gauche$streetInfo';
      case 'sharp right':
        return 'Virage serré à droite$streetInfo';
      case 'uturn':
        return 'Faire demi-tour$streetInfo';
      default:
        return 'Tourner$streetInfo';
    }
  }

  String _getForkInstruction(String modifier, String streetInfo) {
    switch (modifier) {
      case 'left':
        return 'Prendre la branche de gauche$streetInfo';
      case 'right':
        return 'Prendre la branche de droite$streetInfo';
      default:
        return 'Continuer$streetInfo';
    }
  }

  bool get isNavigating => _positionSubscription != null;
  bool get hasReachedDestination {
    if (_currentRoute == null) return false;
    return _currentStepIndex >= _currentRoute!.steps.length - 1;
  }
}
