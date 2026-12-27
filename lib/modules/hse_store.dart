import 'package:sqflite/sqflite.dart';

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

/// Stores HSE incident records in the encrypted application database (v18).
class HseStore {
  HseStore(this.db);

  final Database db;

  Future<List<HseIncident>> load() async {
    final rows = await db.query('commercial_hse_incidents', orderBy: 'id ASC');
    return rows
        .map((m) => HseIncident(
              id: m['id'] as int,
              date: m['date'] as String,
              type: m['type'] as String,
              severity: m['severity'] as String,
              description: m['description'] as String,
              location: (m['location'] as String?) ?? '',
            ))
        .toList();
  }

  Future<void> save(List<HseIncident> incidents) async {
    await db.transaction((txn) async {
      await txn.delete('commercial_hse_incidents');
      final batch = txn.batch();
      for (final incident in incidents) {
        batch.insert(
            'commercial_hse_incidents', incident.toMap());
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> add(HseIncident incident) async {
    await db.insert('commercial_hse_incidents', incident.toMap());
  }
}
