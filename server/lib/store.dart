import 'dart:convert';
import 'dart:io';

import 'package:soora_portal_server/security.dart';

class PortalUser {
  final int id;
  final String username;
  final String passwordHash;
  final String salt;
  final String role; // CLIENT, CONTRACTOR, MANAGER
  final Set<int> grantedContracts; // contract ids user may view

  PortalUser({
    required this.id,
    required this.username,
    required this.passwordHash,
    required this.salt,
    required this.role,
    this.grantedContracts = const {},
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'username': username,
        'password_hash': passwordHash,
        'salt': salt,
        'role': role,
        'granted_contracts': grantedContracts.toList(),
      };

  factory PortalUser.fromMap(Map<String, dynamic> m) => PortalUser(
        id: m['id'] as int,
        username: m['username'] as String,
        passwordHash: m['password_hash'] as String,
        salt: m['salt'] as String,
        role: m['role'] as String,
        grantedContracts:
            (m['granted_contracts'] as List<dynamic>).cast<int>().toSet(),
      );
}

class PortalStore {
  PortalStore._(this._file);

  static Future<PortalStore> create() async {
    final dir = Directory('data');
    await dir.create(recursive: true);
    final file = File('${dir.path}/portal_store.json');
    if (!await file.exists()) {
      await file.writeAsString('{"users":{}}');
    } else if ((await file.readAsString()).isEmpty) {
      await file.writeAsString('{"users":{}}');
    }
    return PortalStore._(file);
  }

  final File _file;

  Map<String, dynamic> _load() => jsonDecode(_file.readAsStringSync());

  void _save(Map<String, dynamic> map) =>
      _file.writeAsStringSync(jsonEncode(map));

  PortalUser? _findUser(String username) {
    final users = _load()['users'] as Map<String, dynamic>?;
    if (users == null || !users.containsKey(username)) return null;
    return PortalUser.fromMap(users[username] as Map<String, dynamic>);
  }

  Future<PortalUser?> getUser(String username) async {
    return _findUser(username);
  }

  Future<PortalUser?> getUserById(int id) async {
    final data = _load();
    final users = data['users'] as Map<String, dynamic>?;
    if (users == null) return null;
    for (final entry in users.entries) {
      final u = PortalUser.fromMap(entry.value as Map<String, dynamic>);
      if (u.id == id) return u;
    }
    return null;
  }

  Future<void> createUser({
    required String username,
    required String password,
    required String role,
  }) async {
    final existing = await getUser(username);
    if (existing != null) throw ArgumentError('User already exists');

    final hashed = await hashPassword(password);
    final nextId = _nextId();
    final user = PortalUser(
      id: nextId,
      username: username,
      passwordHash: hashed['hash']!,
      salt: hashed['salt']!,
      role: role,
      grantedContracts: {},
    );
    final data = _load();
    data['users'][username] = user.toMap();
    _save(data);
  }

  int _nextId() {
    final users = _load()['users'] as Map<String, dynamic>?;
    if (users == null || users.isEmpty) return 1;
    return users.keys
        .map((k) => (users[k] as Map<String, dynamic>)['id'] as int)
        .reduce((a, b) => a > b ? a : b) +
        1;
  }

  Future<void> grantContract(String username, int contractId) async {
    final user = await _findUser(username);
    if (user == null) throw ArgumentError('User not found');
    final data = _load();
    final newGrants = Set<int>.from(user.grantedContracts)..add(contractId);
    data['users'][username] = {
      ...user.toMap(),
      'granted_contracts': newGrants.toList(),
    };
    _save(data);
  }

  Future<List<int>> contractsForUserId(int userId) async {
    final user = await getUserById(userId);
    if (user == null) return <int>[];
    return user.grantedContracts.toList();
  }

  Future<void> revokeContract(String username, int contractId) async {
    final user = await _findUser(username);
    if (user == null) return;
    final data = _load();
    final newGrants = (user.grantedContracts.toList()..remove(contractId)).toSet().toList();
    data['users'][username] = {
      ...user.toMap(),
      'granted_contracts': newGrants,
    };
    _save(data);
  }

  /// Sync queue helpers

  Future<bool> upsertSyncRecord({
    required String clientId,
    required int contractId,
    required String operation,
    required String payload,
  }) async {
    final data = _load();
    final sync = data['sync'] as Map<String, dynamic>? ?? {};
    final perClient = sync[clientId] as Map<String, dynamic>? ?? {};
    final List<dynamic> records = perClient['records'] as List<dynamic>? ?? [];
    final existing = records.where((r) =>
        r['contract_id'] == contractId && r['operation'] == operation);
    final isDuplicate = existing.isNotEmpty;
    // remove any with same clientId+contractId+operation to ensure idempotency
    records.removeWhere((r) =>
        r['contract_id'] == contractId && r['operation'] == operation);
    records.add({
      'contract_id': contractId,
      'operation': operation,
      'payload': payload,
      'created_at': DateTime.now().toIso8601String(),
    });
    perClient['records'] = records;
    sync[clientId] = perClient;
    data['sync'] = sync;
    _save(data);
    return !isDuplicate;
  }

  Future<List<Map<String, dynamic>>> pendingSync({
    required String clientId,
  }) async {
    final data = _load();
    final sync = data['sync'] as Map<String, dynamic>? ?? {};
    final perClient = sync[clientId] as Map<String, dynamic>? ?? {};
    final List<dynamic> records = perClient['records'] as List<dynamic>? ?? [];
    return records
        .where((r) => r['created_at'] != null)
        .map((r) => (r as Map).cast<String, dynamic>())
        .toList();
  }

  Future<void> clearOlderSync({required Duration maxAge}) async {
    final data = _load();
    final sync = data['sync'] as Map<String, dynamic>? ?? {};
    sync.forEach((clientId, perClient) {
      final List<dynamic> records = perClient['records'] as List<dynamic>? ?? [];
      perClient['records'] = records.where((r) {
        final created = DateTime.parse(r['created_at']);
        return created.isAfter(DateTime.now().subtract(maxAge));
      }).toList();
    });
    _save(data);
  }
}
