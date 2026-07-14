import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/route_model.dart';

class FirestoreService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Future<void> saveRoute(RouteModel route, String? userId) async {
    try {
      await _firestore.collection('routes').add({
        ...route.toMap(),
        'userId': userId ?? 'anonymous',
      });
    } catch (e) {
      debugPrint('Error saving route: $e');
    }
  }

  Future<List<RouteModel>> getRecentRoutes({int limit = 10}) async {
    try {
      final QuerySnapshot snapshot = await _firestore
          .collection('routes')
          .orderBy('createdAt', descending: true)
          .limit(limit)
          .get();

      return snapshot.docs
          .map((doc) => RouteModel.fromMap(doc.data() as Map<String, dynamic>))
          .toList();
    } catch (e) {
      debugPrint('Error getting routes: $e');
      return [];
    }
  }
}
