import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import '../models/navigation_model.dart';
import '../services/navigation_service.dart';
import '../services/location_service.dart';
import '../widgets/directions_panel.dart';

class NavigationScreen extends StatefulWidget {
  final LatLng? destination;
  final String? destinationName;

  const NavigationScreen({
    super.key,
    this.destination,
    this.destinationName,
  });

  @override
  State<NavigationScreen> createState() => _NavigationScreenState();
}

class _NavigationScreenState extends State<NavigationScreen> {
  final MapController _mapController = MapController();
  final NavigationService _navigationService = NavigationService();
  final LocationService _locationService = LocationService();
  final TextEditingController _searchController = TextEditingController();

  LatLng? _currentPosition;
  LatLng? _destination;
  String? _destinationName;
  NavigationRoute? _currentRoute;
  TravelMode _navigationMode = TravelMode.driving;
  bool _isLoading = false;
  bool _isNavigating = false;
  bool _isOffRoute = false;
  bool _isRecalculating = false;
  int _currentStepIndex = 0;

  Timer? _offRouteCheckTimer;

  @override
  void initState() {
    super.initState();
    _getCurrentLocation();
    if (widget.destination != null) {
      _destination = widget.destination;
      _destinationName = widget.destinationName;
      _searchController.text = _destinationName ?? '';
    }
  }

  @override
  void dispose() {
    _navigationService.dispose();
    _offRouteCheckTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _getCurrentLocation() async {
    try {
      final position = await _locationService.getCurrentLocation();
      final pos = LatLng(position.latitude, position.longitude);
      setState(() {
        _currentPosition = pos;
      });
      _mapController.move(pos, 15);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur de localisation: $e')),
        );
      }
    }
  }

  void _fitRoute(NavigationRoute route) {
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

  Future<void> _startNavigation() async {
    if (_currentPosition == null || _destination == null) return;

    setState(() {
      _isLoading = true;
    });

    try {
      final route = await _navigationService.getDirections(
        origin: _currentPosition!,
        destination: _destination!,
        mode: _navigationMode,
      );

      setState(() {
        _currentRoute = route;
        _isLoading = false;
        _isNavigating = true;
        _isOffRoute = false;
        _currentStepIndex = 0;
      });

      _fitRoute(route);
      _navigationService.startTracking();
      _startOffRouteDetection();
      _listenToPositionUpdates();
    } catch (e) {
      setState(() {
        _isLoading = false;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur: $e')),
        );
      }
    }
  }

  void _listenToPositionUpdates() {
    _navigationService.positionStream.listen((position) {
      final newPos = LatLng(position.latitude, position.longitude);
      setState(() {
        _currentPosition = newPos;
        _currentStepIndex = _navigationService.currentStepIndex;
      });
      _mapController.move(newPos, 17);

      if (_navigationService.hasReachedDestination) {
        _showArrivalDialog();
      }
    });
  }

  void _startOffRouteDetection() {
    _offRouteCheckTimer?.cancel();
    _offRouteCheckTimer = Timer.periodic(const Duration(seconds: 3), (timer) {
      if (_currentPosition == null || !_isNavigating) return;

      final offRoute = _navigationService.isOffRoute(_currentPosition!);

      if (offRoute && !_isRecalculating) {
        setState(() {
          _isOffRoute = true;
          _isRecalculating = true;
        });
        _recalculateRoute();
      }
    });
  }

  Future<void> _recalculateRoute() async {
    if (_currentPosition == null || _destination == null) return;

    try {
      final route = await _navigationService.getDirections(
        origin: _currentPosition!,
        destination: _destination!,
        mode: _navigationMode,
      );

      setState(() {
        _currentRoute = route;
        _isOffRoute = false;
        _isRecalculating = false;
        _currentStepIndex = 0;
      });

      _fitRoute(route);
    } catch (e) {
      setState(() {
        _isRecalculating = false;
      });
    }
  }

  void _stopNavigation() {
    _navigationService.stopTracking();
    _offRouteCheckTimer?.cancel();
    setState(() {
      _isNavigating = false;
      _isOffRoute = false;
      _isRecalculating = false;
      _currentRoute = null;
      _currentStepIndex = 0;
    });
  }

  void _showArrivalDialog() {
    _navigationService.stopTracking();
    _offRouteCheckTimer?.cancel();
    setState(() {
      _isNavigating = false;
    });

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.flag, color: Color(0xFF2E7D32), size: 28),
            const SizedBox(width: 12),
            Text('Arrivée!', style: GoogleFonts.poppins(fontWeight: FontWeight.bold)),
          ],
        ),
        content: Text(
          'Vous êtes arrivé à ${_destinationName ?? "votre destination"}',
          style: GoogleFonts.poppins(),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              Navigator.of(context).pop();
            },
            child: Text('OK', style: GoogleFonts.poppins(color: const Color(0xFF2E7D32), fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  Future<void> _searchDestination() async {
    final query = _searchController.text.trim();
    if (query.isEmpty) return;

    setState(() {
      _isLoading = true;
    });

    try {
      final locations = await locationFromAddress(query);
      if (locations.isNotEmpty) {
        final location = locations.first;
        final dest = LatLng(location.latitude, location.longitude);

        setState(() {
          _destination = dest;
          _destinationName = query;
          _isLoading = false;
        });

        _mapController.move(dest, 14);

        if (_currentPosition != null) {
          _startNavigation();
        }
      } else {
        setState(() {
          _isLoading = false;
        });
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Aucun résultat trouvé')),
          );
        }
      }
    } catch (e) {
      setState(() {
        _isLoading = false;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur de recherche: $e')),
        );
      }
    }
  }

  void _onMapTap(TapPosition tapPosition, LatLng position) {
    if (_isNavigating) return;

    setState(() {
      _destination = position;
    });

    _startNavigation();
  }

  List<Marker> _buildMarkers() {
    final markers = <Marker>[];

    if (_currentPosition != null) {
      markers.add(
        Marker(
          point: _currentPosition!,
          width: 40,
          height: 40,
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFF2E7D32),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 3),
            ),
            child: const Icon(Icons.person, color: Colors.white, size: 22),
          ),
        ),
      );
    }

    if (_destination != null) {
      markers.add(
        Marker(
          point: _destination!,
          width: 50,
          height: 50,
          child: Container(
            decoration: BoxDecoration(
              color: Colors.red,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 3),
            ),
            child: const Icon(Icons.flag, color: Colors.white, size: 22),
          ),
        ),
      );
    }

    return markers;
  }

  List<Polyline> _buildPolylines() {
    final polylines = <Polyline>[];

    if (_currentRoute != null && _currentRoute!.points.length > 1) {
      polylines.add(
        Polyline(
          points: _currentRoute!.points,
          color: _navigationMode == TravelMode.driving
              ? const Color(0xFF1565C0)
              : const Color(0xFF2E7D32),
          strokeWidth: 6,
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
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: _currentPosition ?? const LatLng(36.7538, 3.0588),
              initialZoom: 14,
              onTap: _onMapTap,
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.kharja.kharja',
              ),
              PolylineLayer(polylines: _buildPolylines()),
              MarkerLayer(markers: _buildMarkers()),
            ],
          ),
          _buildTopBar(),
          if (_isNavigating) _buildModeToggleButton(),
          if (_isNavigating)
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: DirectionsPanel(
                route: _currentRoute,
                currentStepIndex: _currentStepIndex,
                mode: _navigationMode,
                isOffRoute: _isOffRoute,
                onStop: _stopNavigation,
              ),
            ),
          if (!_isNavigating) _buildDestinationSearch(),
          if (_isLoading)
            Container(
              color: Colors.black.withValues(alpha: 0.3),
              child: const Center(
                child: CircularProgressIndicator(color: Color(0xFF2E7D32)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTopBar() {
    return Positioned(
      top: MediaQuery.of(context).padding.top + 10,
      left: 16,
      right: 16,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.1), blurRadius: 20, offset: const Offset(0, 5)),
          ],
        ),
        child: Row(
          children: [
            IconButton(
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.arrow_back_ios),
              color: const Color(0xFF2E7D32),
            ),
            Expanded(
              child: TextField(
                controller: _searchController,
                decoration: InputDecoration(
                  hintText: 'Rechercher une destination...',
                  hintStyle: GoogleFonts.poppins(fontSize: 14),
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                style: GoogleFonts.poppins(fontSize: 14),
                onSubmitted: (_) => _searchDestination(),
              ),
            ),
            IconButton(
              onPressed: _searchDestination,
              icon: const Icon(Icons.search),
              color: const Color(0xFF2E7D32),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildModeToggleButton() {
    return Positioned(
      top: MediaQuery.of(context).padding.top + 70,
      right: 16,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.1), blurRadius: 10, offset: const Offset(0, 2)),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildModeButton(icon: Icons.directions_car, mode: TravelMode.driving, label: 'Voiture'),
            Container(width: 1, height: 36, color: Colors.grey.shade200),
            _buildModeButton(icon: Icons.directions_walk, mode: TravelMode.walking, label: 'Marche'),
          ],
        ),
      ),
    );
  }

  Widget _buildModeButton({
    required IconData icon,
    required TravelMode mode,
    required String label,
  }) {
    final isSelected = _navigationMode == mode;
    return GestureDetector(
      onTap: () {
        if (_navigationMode != mode) {
          setState(() {
            _navigationMode = mode;
          });
          if (_isNavigating && _destination != null) {
            _startNavigation();
          }
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF2E7D32) : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: isSelected ? Colors.white : Colors.grey[600], size: 22),
            const SizedBox(width: 6),
            Text(
              label,
              style: GoogleFonts.poppins(
                fontSize: 13,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                color: isSelected ? Colors.white : Colors.grey[600],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDestinationSearch() {
    return Positioned(
      bottom: 24,
      left: 16,
      right: 16,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.1), blurRadius: 20, offset: const Offset(0, -5)),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.navigation, size: 48, color: Colors.grey[400]),
            const SizedBox(height: 12),
            Text(
              'Recherchez une destination',
              style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w500, color: Colors.grey[700]),
            ),
            const SizedBox(height: 4),
            Text(
              'ou appuyez longuement sur la carte',
              style: GoogleFonts.poppins(fontSize: 13, color: Colors.grey[400]),
            ),
          ],
        ),
      ),
    );
  }
}
