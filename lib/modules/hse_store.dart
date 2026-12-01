import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class HseIncident {
  const HseIncident({
    required this.id,
    required this.date,
    required this.type,
    required this.severity,
    required this.description,
    this.location = '',
  });

  final int id;
  final String date;
  final String type; // INCIDENT, NEAR_MISS, UNSAFE_ACT, SAFETY_OBSERVATION
  final String severity; // LOW, MEDIUM, HIGH, CRITICAL
  final String description;
  final String location;

  Map<String, dynamic> toMap() => {
        'id': id,
        'date': date,
        'type': type,
        'severity': severity,
        'description': description,
        'location': location,
      };

  factory HseIncident.fromMap(Map<String, dynamic> m) => HseIncident(
        id: m['id'] as int,
        date: m['date'] as String,
        type: m['type'] as String,
        severity: m['severity'] as String,
        description: m['description'] as String,
        location: (m['location'] as String?) ?? '',
      );
}

class HseStore {
  static const _key = 'hse_incidents_v1';

  Future<List<HseIncident>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return <HseIncident>[];
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .map((e) => HseIncident.fromMap(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> save(List<HseIncident> incidents) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _key, jsonEncode(incidents.map((e) => e.toMap()).toList()));
  }

  Future<void> add(HseIncident incident) async {
    final incidents = await load();
    incidents.add(incident);
    await save(incidents);
  }
}
