import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import '../services/location_service.dart';
import '../services/route_service.dart';
import '../services/firestore_service.dart';
import '../models/route_model.dart';
import '../widgets/radius_selector.dart';
import 'navigation_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final MapController _mapController = MapController();
  final LocationService _locationService = LocationService();
  final RouteService _routeService = RouteService();
  final FirestoreService _firestoreService = FirestoreService();

  LatLng? _currentPosition;
  LatLng? _realtimePosition;
  RouteModel? _currentRoute;
  bool _isLoadingLocation = true;
  bool _isGeneratingRoute = false;
  bool _hasError = false;
  String _errorMessage = '';
  double _selectedRadius = 3;

  bool _isWalking = false;
  int _reachedPointIndex = 0;
  double _distanceWalked = 0;
  double _totalRouteDistance = 0;

  StreamSubscription<Position>? _positionSubscription;
  Timer? _arrivalCheckTimer;

  @override
  void initState() {
    super.initState();
    _getCurrentLocation();
  }

  @override
  void dispose() {
    _positionSubscription?.cancel();
    _arrivalCheckTimer?.cancel();
    super.dispose();
  }

  Future<void> _getCurrentLocation() async {
    try {
      setState(() {
        _isLoadingLocation = true;
        _hasError = false;
      });

      final position = await _locationService.getCurrentLocation();
      final userLocation = LatLng(position.latitude, position.longitude);

      setState(() {
        _currentPosition = userLocation;
        _realtimePosition = userLocation;
        _isLoadingLocation = false;
      });

      _mapController.move(userLocation, 15);
    } catch (e) {
      setState(() {
        _isLoadingLocation = false;
        _hasError = true;
        _errorMessage = e.toString();
      });
    }
  }

  Future<void> _generateRoute() async {
    if (_currentPosition == null || _isGeneratingRoute) return;

    setState(() {
      _isGeneratingRoute = true;
      _hasError = false;
      _isWalking = false;
      _reachedPointIndex = 0;
      _distanceWalked = 0;
    });

    try {
      final route = await _routeService.generateRandomRoute(
        _currentPosition!,
        _selectedRadius,
      );

      double totalDist = 0;
      for (int i = 0; i < route.points.length - 1; i++) {
        totalDist += _calculateDistance(route.points[i], route.points[i + 1]);
      }

      setState(() {
        _currentRoute = route;
        _totalRouteDistance = totalDist;
        _isGeneratingRoute = false;
      });

      _saveRoute(route);
      _fitMapToRoute(route);
    } catch (e) {
      setState(() {
        _isGeneratingRoute = false;
        _hasError = true;
        _errorMessage = 'Erreur lors de la génération du trajet';
      });
    }
  }

  Future<void> _fitMapToRoute(RouteModel route) async {
    if (route.points.isEmpty) return;

    double minLat = route.points.first.latitude;
    double maxLat = route.points.first.latitude;
    double minLng = route.points.first.longitude;
    double maxLng = route.points.first.longitude;

    for (final point in route.points) {
      if (point.latitude < minLat) minLat = point.latitude;
      if (point.latitude > maxLat) maxLat = point.latitude;
      if (point.longitude < minLng) minLng = point.longitude;
      if (point.longitude > maxLng) maxLng = point.longitude;
    }

    final center = LatLng((minLat + maxLat) / 2, (minLng + maxLng) / 2);
    final latSpan = maxLat - minLat;
    final lngSpan = maxLng - minLng;
    final maxSpan = max(latSpan, lngSpan);

    double zoom = 15;
    if (maxSpan > 0.05) zoom = 12;
    else if (maxSpan > 0.02) zoom = 13;
    else if (maxSpan > 0.01) zoom = 14;

    _mapController.move(center, zoom);
  }

  void _startWalking() {
    if (_currentRoute == null) return;

    setState(() {
      _isWalking = true;
      _reachedPointIndex = 0;
      _distanceWalked = 0;
    });

    _positionSubscription?.cancel();
    _positionSubscription = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 3,
      ),
    ).listen((position) {
      final newPos = LatLng(position.latitude, position.longitude);
      setState(() {
        _realtimePosition = newPos;
      });
      _checkRouteProgress(newPos);
      _mapController.move(newPos, 17);
    });

    if (_realtimePosition != null) {
      _mapController.move(_realtimePosition!, 17);
    }
  }

  void _checkRouteProgress(LatLng userPosition) {
    if (_currentRoute == null || !_isWalking) return;

    final points = _currentRoute!.points;
    if (points.isEmpty) return;

    int closestIndex = _reachedPointIndex;
    double minDist = double.infinity;

    final searchEnd = min(_reachedPointIndex + 20, points.length);
    for (int i = max(0, _reachedPointIndex - 2); i < searchEnd; i++) {
      final dist = _calculateDistance(userPosition, points[i]);
      if (dist < minDist) {
        minDist = dist;
        closestIndex = i;
      }
    }

    if (closestIndex > _reachedPointIndex) {
      double newDistance = _distanceWalked;
      for (int i = _reachedPointIndex; i < closestIndex; i++) {
        newDistance += _calculateDistance(points[i], points[i + 1]);
      }

      setState(() {
        _reachedPointIndex = closestIndex;
        _distanceWalked = newDistance;
      });
    }
  }

  void _stopWalking() {
    _positionSubscription?.cancel();
    _arrivalCheckTimer?.cancel();
    setState(() {
      _isWalking = false;
      _reachedPointIndex = 0;
      _distanceWalked = 0;
    });
    if (_currentPosition != null) {
      _mapController.move(_currentPosition!, 15);
    }
  }

  Future<void> _saveRoute(RouteModel route) async {
    await _firestoreService.saveRoute(route, null);
  }

  void _openNavigation() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => NavigationScreen(
          destination: _currentPosition,
        ),
      ),
    );
  }

  double _calculateDistance(LatLng p1, LatLng p2) {
    return const Distance().distance(p1, p2);
  }

  List<Marker> _buildMarkers() {
    final markers = <Marker>[];

    if (_currentRoute != null && _currentRoute!.points.isNotEmpty) {
      markers.add(
        Marker(
          point: _currentRoute!.points.first,
          width: 44,
          height: 44,
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFF2E7D32),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 3),
              boxShadow: [
                BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 6, offset: const Offset(0, 2)),
              ],
            ),
            child: const Icon(Icons.play_arrow, color: Colors.white, size: 24),
          ),
        ),
      );

      markers.add(
        Marker(
          point: _currentRoute!.points.last,
          width: 44,
          height: 44,
          child: Container(
            decoration: BoxDecoration(
              color: Colors.red,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 3),
              boxShadow: [
                BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 6, offset: const Offset(0, 2)),
              ],
            ),
            child: const Icon(Icons.flag, color: Colors.white, size: 22),
          ),
        ),
      );
    }

    if (_isWalking && _realtimePosition != null) {
      markers.add(
        Marker(
          point: _realtimePosition!,
          width: 24,
          height: 24,
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFF1565C0),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2),
            ),
          ),
        ),
      );
    }

    return markers;
  }

  List<Polyline> _buildPolylines() {
    final polylines = <Polyline>[];

    if (_currentRoute == null || _currentRoute!.points.isEmpty) return polylines;

    if (_isWalking) {
      final walkedPoints = _currentRoute!.points.sublist(
        0,
        min(_reachedPointIndex + 1, _currentRoute!.points.length),
      );
      final remainingPoints = _currentRoute!.points.sublist(
        _reachedPointIndex,
      );

      if (walkedPoints.length > 1) {
        polylines.add(
          Polyline(
            points: walkedPoints,
            color: Colors.grey,
            strokeWidth: 5,
          ),
        );
      }
      if (remainingPoints.length > 1) {
        polylines.add(
          Polyline(
            points: remainingPoints,
            color: const Color(0xFF2E7D32),
            strokeWidth: 6,
          ),
        );
      }
    } else {
      polylines.add(
        Polyline(
          points: _currentRoute!.points,
          color: const Color(0xFF2E7D32),
          strokeWidth: 7,
        ),
      );
    }

    return polylines;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          _buildMap(),
          _buildTopBar(),
          if (_isWalking) _buildWalkingPanel(),
          if (!_isWalking) _buildBottomPanel(),
        ],
      ),
      floatingActionButton: _buildMainButton(),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
    );
  }

  Widget _buildMap() {
    if (_currentPosition == null) {
      return Container(
        color: Colors.grey[100],
        child: Center(
          child: _isLoadingLocation
              ? const Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: Color(0xFF2E7D32)),
                    SizedBox(height: 16),
                    Text('Chargement de la position...'),
                  ],
                )
              : _hasError
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.error_outline, size: 48, color: Colors.red),
                        const SizedBox(height: 16),
                        Text(_errorMessage, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        ElevatedButton(
                          onPressed: _getCurrentLocation,
                          child: const Text('Réessayer'),
                        ),
                      ],
                    )
                  : const Text('Position non disponible'),
        ),
      );
    }

    return FlutterMap(
      mapController: _mapController,
      options: MapOptions(
        initialCenter: _currentPosition!,
        initialZoom: 15,
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.kharja.kharja',
        ),
        PolylineLayer(polylines: _buildPolylines()),
        MarkerLayer(markers: _buildMarkers()),
      ],
    );
  }

  Widget _buildTopBar() {
    return Positioned(
      top: MediaQuery.of(context).padding.top + 10,
      left: 16,
      right: 16,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.1),
              blurRadius: 20,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: const Color(0xFF2E7D32),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.directions_walk, color: Colors.white, size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Kharja',
                    style: GoogleFonts.poppins(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: const Color(0xFF2E7D32),
                    ),
                  ),
                  Text(
                    _isWalking ? 'En marche...' : 'Trouvez votre prochaine marche',
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      color: _isWalking ? const Color(0xFF1565C0) : Colors.grey[500],
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: _getCurrentLocation,
              icon: const Icon(Icons.my_location),
              color: const Color(0xFF2E7D32),
            ),
            IconButton(
              onPressed: _openNavigation,
              icon: const Icon(Icons.navigation),
              color: const Color(0xFF2E7D32),
              tooltip: 'Navigation',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWalkingPanel() {
    if (_currentRoute == null) return const SizedBox.shrink();

    final remaining = _totalRouteDistance - _distanceWalked;
    final progress = _totalRouteDistance > 0
        ? (_distanceWalked / _totalRouteDistance).clamp(0.0, 1.0)
        : 0.0;

    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.1),
              blurRadius: 20,
              offset: const Offset(0, -5),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(color: Colors.grey[300], borderRadius: BorderRadius.circular(2)),
            ),
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 6,
                backgroundColor: Colors.grey[200],
                valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF2E7D32)),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildWalkingStat(Icons.straighten, '${(remaining / 1000).toStringAsFixed(1)} km', 'Restant'),
                Container(width: 1, height: 30, color: Colors.grey[200]),
                _buildWalkingStat(Icons.check_circle_outline, '${(_distanceWalked / 1000).toStringAsFixed(1)} km', 'Parcouru'),
                Container(width: 1, height: 30, color: Colors.grey[200]),
                _buildWalkingStat(Icons.percent, '${(progress * 100).round()}%', 'Progression'),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _stopWalking,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.red,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: Text(
                  'Arrêter',
                  style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ),
            ),
            const SizedBox(height: 100),
          ],
        ),
      ),
    );
  }

  Widget _buildWalkingStat(IconData icon, String value, String label) {
    return Column(
      children: [
        Icon(icon, color: const Color(0xFF2E7D32), size: 22),
        const SizedBox(height: 4),
        Text(
          value,
          style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.black87),
        ),
        Text(label, style: GoogleFonts.poppins(fontSize: 11, color: Colors.grey[500])),
      ],
    );
  }

  Widget _buildBottomPanel() {
    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          RadiusSelector(
            selectedRadius: _selectedRadius,
            onRadiusChanged: (radius) {
              setState(() {
                _selectedRadius = radius;
              });
            },
          ),
          const SizedBox(height: 12),
          _buildRouteInfoPanel(),
          const SizedBox(height: 100),
        ],
      ),
    );
  }

  Widget _buildRouteInfoPanel() {
    if (_isGeneratingRoute) {
      return Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.1), blurRadius: 20, offset: const Offset(0, -5)),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 40,
              height: 40,
              child: CircularProgressIndicator(color: Color(0xFF2E7D32), strokeWidth: 3),
            ),
            const SizedBox(height: 16),
            Text(
              'Génération du trajet...',
              style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w500, color: Colors.grey[600]),
            ),
          ],
        ),
      );
    }

    if (_currentRoute == null) {
      return Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.1), blurRadius: 20, offset: const Offset(0, -5)),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.directions_walk, size: 48, color: Colors.grey[400]),
            const SizedBox(height: 12),
            Text(
              'Appuyez pour générer un trajet',
              style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w500, color: Colors.grey[600]),
            ),
            const SizedBox(height: 8),
            Text(
              'Un itinéraire aléatoire sera créé\nautour de votre position',
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(fontSize: 13, color: Colors.grey[400]),
            ),
          ],
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.1), blurRadius: 20, offset: const Offset(0, -5)),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.grey[300], borderRadius: BorderRadius.circular(2))),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'Votre Trajet',
            style: GoogleFonts.poppins(fontSize: 20, fontWeight: FontWeight.bold, color: const Color(0xFF2E7D32)),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _buildStatItem(Icons.straighten, 'Distance', '${_currentRoute!.distanceKm.toStringAsFixed(1)} km'),
              Container(width: 1, height: 40, color: Colors.grey[200]),
              _buildStatItem(Icons.access_time, 'Durée', '${_currentRoute!.durationMinutes} min'),
              Container(width: 1, height: 40, color: Colors.grey[200]),
              _buildStatItem(Icons.local_fire_department, 'Calories', '~${(_currentRoute!.distanceKm * 60).round()} cal'),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Appuyez sur "Commencer la marche" pour démarrer',
            style: GoogleFonts.poppins(fontSize: 12, color: Colors.grey[400]),
          ),
        ],
      ),
    );
  }

  Widget _buildStatItem(IconData icon, String label, String value) {
    return Column(
      children: [
        Icon(icon, color: const Color(0xFF2E7D32), size: 28),
        const SizedBox(height: 8),
        Text(value, style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black87)),
        Text(label, style: GoogleFonts.poppins(fontSize: 12, color: Colors.grey[500])),
      ],
    );
  }

  Widget _buildMainButton() {
    if (_isWalking) return const SizedBox.shrink();

    if (_currentRoute != null) {
      return Container(
        margin: const EdgeInsets.only(bottom: 280),
        child: FloatingActionButton.extended(
          onPressed: _startWalking,
          backgroundColor: const Color(0xFF1565C0),
          foregroundColor: Colors.white,
          elevation: 8,
          icon: const Icon(Icons.play_arrow),
          label: Text(
            'Commencer la marche',
            style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w600),
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 280),
      child: FloatingActionButton.extended(
        onPressed: _isGeneratingRoute ? null : _generateRoute,
        backgroundColor: const Color(0xFF2E7D32),
        foregroundColor: Colors.white,
        elevation: 8,
        icon: _isGeneratingRoute
            ? const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
              )
            : const Icon(Icons.autorenew),
        label: Text(
          _isGeneratingRoute ? 'Génération...' : 'Donne moi un trajet',
          style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}
