import 'package:flutter_test/flutter_test.dart';
import 'package:graph_coloring/features/age_gate/data/repositories/age_gate_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _InMemoryAgeGateStore implements AgeGateKeyValueStore {
  _InMemoryAgeGateStore([Map<String, String>? initial])
      : data = Map<String, String>.from(initial ?? <String, String>{});

  final Map<String, String> data;
  bool throwOnRead = false;
  String? failOnSetKey;
  bool failOnSetOnce = false;
  String? failOnRemoveKey;

  @override
  Future<bool> containsKey(String key) async {
    if (throwOnRead) throw Exception('Simulated read failure');
    return data.containsKey(key);
  }

  @override
  Future<String?> getString(String key) async {
    if (throwOnRead) throw Exception('Simulated read failure');
    return data[key];
  }

  @override
  Future<void> remove(String key) async {
    if (failOnRemoveKey == key) {
      throw Exception('Simulated remove failure on $key');
    }
    data.remove(key);
  }

  @override
  Future<void> setString(String key, String value) async {
    if (failOnSetKey == key) {
      if (failOnSetOnce) {
        failOnSetKey = null;
        failOnSetOnce = false;
      }
      throw Exception('Simulated write failure on $key');
    }
    data[key] = value;
  }
}

void main() {
  const String validIsoTimestamp = '2026-06-15T10:30:00.000Z';

  group('AgeGateRepository (v3 Neutral DOB Schema & Migration)', () {
    test(
        'persists and retrieves child, teen, and older with v3 schema, storing ONLY category, version, and timestamp (never raw DOB)',
        () async {
      final DateTime fixedTime = DateTime.utc(2026, 6, 15, 10, 30, 0);

      for (final String category in <String>[
        AgeGateRepository.categoryChild,
        AgeGateRepository.categoryTeen,
        AgeGateRepository.categoryOlder,
      ]) {
        final store = _InMemoryAgeGateStore();
        final repo = AgeGateRepository(store: store);

        await repo.persistAgeCategory(category, verifiedAt: fixedTime);

        expect(store.data.keys.toSet(), <String>{
          AgeGateRepository.userAgeCategoryKey,
          AgeGateRepository.userAgeCategoryVersionKey,
          AgeGateRepository.userAgeCategoryVerifiedAtKey,
        });
        expect(store.data[AgeGateRepository.userAgeCategoryKey], category);
        expect(
          store.data[AgeGateRepository.userAgeCategoryVersionKey],
          AgeGateRepository.currentSchemaVersion.toString(),
        );
        expect(
          store.data[AgeGateRepository.userAgeCategoryVerifiedAtKey],
          validIsoTimestamp,
        );
        expect(await repo.getVerifiedAgeCategory(), category);
        expect(await repo.getVerifiedAtTimestamp(), fixedTime);
      }
    });

    test(
        'invalidates and purges ALL legacy v2 three-choice values (child, teen, older) while preserving unrelated game progress and settings',
        () async {
      for (final String legacyCategory in <String>[
        AgeGateRepository.categoryChild,
        AgeGateRepository.categoryTeen,
        AgeGateRepository.categoryOlder,
      ]) {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'campaign_progress_v1': '{"completed":["c1_l01"],"stars":{"c1_l01":3}}',
          'game_sound_enabled': false,
          'game_colored_lines_enabled': true,
          'tutorial_completed': true,
          AgeGateRepository.userAgeCategoryKey: legacyCategory,
          AgeGateRepository.userAgeCategoryVersionKey: '2',
        });

        final repo = AgeGateRepository.fromLegacySharedPreferences();
        expect(await repo.getVerifiedAgeCategory(), isNull);

        final SharedPreferences prefs = await SharedPreferences.getInstance();
        // Legacy age keys must be purged
        expect(prefs.containsKey(AgeGateRepository.userAgeCategoryKey), isFalse);
        expect(
          prefs.containsKey(AgeGateRepository.userAgeCategoryVersionKey),
          isFalse,
        );
        expect(
          prefs.containsKey(AgeGateRepository.userAgeCategoryVerifiedAtKey),
          isFalse,
        );

        // Unrelated game progress & settings MUST remain intact
        expect(
          prefs.getString('campaign_progress_v1'),
          '{"completed":["c1_l01"],"stars":{"c1_l01":3}}',
        );
        expect(prefs.getBool('game_sound_enabled'), isFalse);
        expect(prefs.getBool('game_colored_lines_enabled'), isTrue);
        expect(prefs.getBool('tutorial_completed'), isTrue);
      }
    });

    test('returns null when age category is missing', () async {
      final store = _InMemoryAgeGateStore();
      final repo = AgeGateRepository(store: store);

      expect(await repo.getVerifiedAgeCategory(), isNull);
    });

    test('purges orphaned schema version or timestamp keys when category is missing',
        () async {
      final store = _InMemoryAgeGateStore(<String, String>{
        AgeGateRepository.userAgeCategoryVersionKey: '3',
        AgeGateRepository.userAgeCategoryVerifiedAtKey: validIsoTimestamp,
      });
      final repo = AgeGateRepository(store: store);

      expect(await repo.getVerifiedAgeCategory(), isNull);
      expect(store.data, isEmpty);
    });

    test('returns null and purges partial records missing or with corrupt verification timestamp',
        () async {
      for (final String? badTimestamp in <String?>[null, '', '   ', 'not-a-date']) {
        final store = _InMemoryAgeGateStore(<String, String>{
          AgeGateRepository.userAgeCategoryKey: AgeGateRepository.categoryOlder,
          AgeGateRepository.userAgeCategoryVersionKey: '3',
          AgeGateRepository.userAgeCategoryVerifiedAtKey: ?badTimestamp,
        });
        final repo = AgeGateRepository(store: store);

        expect(await repo.getVerifiedAgeCategory(), isNull);
        expect(store.data, isEmpty);
      }
    });

    test('returns null and purges invalid or corrupt category values',
        () async {
      for (final String corrupt in <String>[
        '',
        'adult',
        'unknown',
        'CHILD',
        '18+',
      ]) {
        final store = _InMemoryAgeGateStore(<String, String>{
          AgeGateRepository.userAgeCategoryKey: corrupt,
          AgeGateRepository.userAgeCategoryVersionKey: '3',
          AgeGateRepository.userAgeCategoryVerifiedAtKey: validIsoTimestamp,
        });
        final repo = AgeGateRepository(store: store);

        expect(await repo.getVerifiedAgeCategory(), isNull);
        expect(store.data, isEmpty);
      }
    });

    test('returns null and purges entries with missing or unsupported schema version',
        () async {
      for (final String? badVersion in <String?>[null, '', '1', '2', '4', 'abc']) {
        final initial = <String, String>{
          AgeGateRepository.userAgeCategoryKey: AgeGateRepository.categoryOlder,
          AgeGateRepository.userAgeCategoryVerifiedAtKey: validIsoTimestamp,
          AgeGateRepository.userAgeCategoryVersionKey: ?badVersion,
        };
        final store = _InMemoryAgeGateStore(initial);
        final repo = AgeGateRepository(store: store);

        expect(await repo.getVerifiedAgeCategory(), isNull);
        expect(store.data, isEmpty);
      }
    });

    test('rejects invalid category passed to persistAgeCategory', () async {
      final store = _InMemoryAgeGateStore();
      final repo = AgeGateRepository(store: store);

      expect(
        () => repo.persistAgeCategory('invalid'),
        throwsArgumentError,
      );
      expect(store.data, isEmpty);
    });

    test('propagates storage read failures without swallowing error', () async {
      final store = _InMemoryAgeGateStore()..throwOnRead = true;
      final repo = AgeGateRepository(store: store);

      await expectLater(repo.getVerifiedAgeCategory(), throwsException);
    });

    test('fails closed when version commit write fails (no verified state produced)',
        () async {
      final store = _InMemoryAgeGateStore(<String, String>{
        AgeGateRepository.userAgeCategoryKey: AgeGateRepository.categoryChild,
        AgeGateRepository.userAgeCategoryVersionKey: '3',
        AgeGateRepository.userAgeCategoryVerifiedAtKey: validIsoTimestamp,
      })
        ..failOnSetKey = AgeGateRepository.userAgeCategoryVersionKey;

      final repo = AgeGateRepository(store: store);

      await expectLater(
        repo.persistAgeCategory(AgeGateRepository.categoryOlder),
        throwsException,
      );

      // Rollback also hits failOnSetKey on version key, so version key stays removed
      // (fail-closed: never commits uncommitted category as verified).
      store.failOnSetKey = null;
      expect(await repo.getVerifiedAgeCategory(), isNull);
    });

    test('fails closed when timestamp write fails on fresh install', () async {
      final store = _InMemoryAgeGateStore()
        ..failOnSetKey = AgeGateRepository.userAgeCategoryVerifiedAtKey;

      final repo = AgeGateRepository(store: store);

      await expectLater(
        repo.persistAgeCategory(AgeGateRepository.categoryOlder),
        throwsException,
      );

      store.failOnSetKey = null;
      expect(await repo.getVerifiedAgeCategory(), isNull);
      expect(store.data, isEmpty);
    });

    test('rolls back cleanly to previous valid v3 trio when category write fails',
        () async {
      final store = _InMemoryAgeGateStore(<String, String>{
        AgeGateRepository.userAgeCategoryKey: AgeGateRepository.categoryChild,
        AgeGateRepository.userAgeCategoryVersionKey: '3',
        AgeGateRepository.userAgeCategoryVerifiedAtKey: validIsoTimestamp,
      })
        ..failOnSetKey = AgeGateRepository.userAgeCategoryKey
        ..failOnSetOnce = true;

      final repo = AgeGateRepository(store: store);

      await expectLater(
        repo.persistAgeCategory(AgeGateRepository.categoryOlder),
        throwsException,
      );

      expect(
        await repo.getVerifiedAgeCategory(),
        AgeGateRepository.categoryChild,
      );
      expect(
        store.data[AgeGateRepository.userAgeCategoryVerifiedAtKey],
        validIsoTimestamp,
      );
    });

    test(
        'clearGameProgressPreservingAge clears game keys, preserves all 3 v3 age keys, and never creates an adult state when unverified',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'campaign_progress_v1': '{"stars": 12}',
        'game_sound_enabled': false,
        'game_colored_lines_enabled': true,
        AgeGateRepository.userAgeCategoryKey: AgeGateRepository.categoryTeen,
        AgeGateRepository.userAgeCategoryVersionKey: '3',
        AgeGateRepository.userAgeCategoryVerifiedAtKey: validIsoTimestamp,
      });

      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await AgeGateRepository.clearGameProgressPreservingAge(prefs);

      expect(prefs.containsKey('campaign_progress_v1'), isFalse);
      expect(prefs.containsKey('game_sound_enabled'), isFalse);
      expect(prefs.containsKey('game_colored_lines_enabled'), isFalse);
      expect(
        prefs.getString(AgeGateRepository.userAgeCategoryKey),
        AgeGateRepository.categoryTeen,
      );
      expect(
        prefs.getString(AgeGateRepository.userAgeCategoryVersionKey),
        '3',
      );
      expect(
        prefs.getString(AgeGateRepository.userAgeCategoryVerifiedAtKey),
        validIsoTimestamp,
      );

      // When unverified, Reset Progress must NOT create any verified age state
      SharedPreferences.setMockInitialValues(<String, Object>{
        'campaign_progress_v1': '{"stars": 5}',
      });
      final SharedPreferences unverifiedPrefs =
          await SharedPreferences.getInstance();
      await AgeGateRepository.clearGameProgressPreservingAge(unverifiedPrefs);
      final unverifiedRepo = AgeGateRepository.fromLegacySharedPreferences();
      expect(await unverifiedRepo.getVerifiedAgeCategory(), isNull);
    });
  });
}
