import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Minimal key-value storage contract used by [AgeGateRepository].
///
/// Enables:
/// 1. Physical isolation of age verification data in Android Preferences
///    DataStore (`SharedPreferencesAsync` -> `files/datastore/FlutterSharedPreferences.preferences_pb`)
///    so Android Auto Backup can exclude age verification without disabling
///    unrelated game progress backup in legacy `FlutterSharedPreferences.xml`.
/// 2. Deterministic error injection and rollback testing in unit tests.
abstract class AgeGateKeyValueStore {
  Future<String?> getString(String key);
  Future<void> setString(String key, String value);
  Future<void> remove(String key);
  Future<bool> containsKey(String key);
}

/// Default production store backed by [SharedPreferencesAsync].
///
/// On Android (`shared_preferences_android`), [SharedPreferencesAsync] writes
/// to Preferences DataStore (`files/datastore/FlutterSharedPreferences.preferences_pb`),
/// separate from legacy `SharedPreferences.getInstance()` (`FlutterSharedPreferences.xml`)
/// used for game progress. This allows Android Auto Backup exclusion rules to
/// exclude age verification across reinstalls/device transfers without disabling
/// game progress backup.
class SharedPreferencesAsyncAgeGateStore implements AgeGateKeyValueStore {
  SharedPreferencesAsyncAgeGateStore([SharedPreferencesAsync? prefs])
      : _prefs = prefs ?? SharedPreferencesAsync();

  final SharedPreferencesAsync _prefs;

  @override
  Future<String?> getString(String key) => _prefs.getString(key);

  @override
  Future<void> setString(String key, String value) =>
      _prefs.setString(key, value);

  @override
  Future<void> remove(String key) => _prefs.remove(key);

  @override
  Future<bool> containsKey(String key) => _prefs.containsKey(key);
}

/// Legacy [SharedPreferences] store adapter used in widget/unit test bindings
/// where `SharedPreferences.setMockInitialValues` registers only the legacy
/// platform channel, or when an explicit [SharedPreferences] instance is injected.
class LegacySharedPreferencesAgeGateStore implements AgeGateKeyValueStore {
  LegacySharedPreferencesAgeGateStore({
    Future<SharedPreferences> Function()? prefsProvider,
  }) : _prefsProvider = prefsProvider ?? SharedPreferences.getInstance;

  final Future<SharedPreferences> Function() _prefsProvider;

  @override
  Future<String?> getString(String key) async {
    final SharedPreferences prefs = await _prefsProvider();
    return prefs.getString(key);
  }

  @override
  Future<void> setString(String key, String value) async {
    final SharedPreferences prefs = await _prefsProvider();
    final bool ok = await prefs.setString(key, value);
    if (!ok) {
      throw StateError('Failed to persist SharedPreferences key: $key');
    }
  }

  @override
  Future<void> remove(String key) async {
    final SharedPreferences prefs = await _prefsProvider();
    final bool ok = await prefs.remove(key);
    if (!ok) {
      throw StateError('Failed to remove SharedPreferences key: $key');
    }
  }

  @override
  Future<bool> containsKey(String key) async {
    final SharedPreferences prefs = await _prefsProvider();
    return prefs.containsKey(key);
  }
}

/// Repository managing persistent neutral Date of Birth (DOB) age verification
/// for Google Play Families & AdMob compliance.
///
/// Maintains three distinct derived age categories (raw DOB is NEVER stored):
/// - `'child'`: 0–12 years old
/// - `'teen'`: 13–17 years old
/// - `'older'`: 18 years or older
///
/// Guarantees:
/// - Schema version validation (`currentSchemaVersion == 3`, neutral DOB flow).
/// - Automatic invalidation and cleanup of legacy v2 three-choice button records
///   (and any unversioned/v1/corrupt/partial records) without touching game data.
/// - Stores ONLY derived category, schema version, and UTC ISO-8601 verification
///   timestamp — never the raw date of birth.
/// - 4-step crash-safe commit order (invalidate version -> write category ->
///   write timestamp -> write version) with explicit rollback on write failure.
/// - Fail-closed retrieval returning `null` for missing, legacy, partial, or
///   corrupt records.
class AgeGateRepository {
  AgeGateRepository({AgeGateKeyValueStore? store})
      : _store = store ?? _createDefaultStore();

  /// Convenience factory binding directly to a [SharedPreferences] provider.
  factory AgeGateRepository.fromLegacySharedPreferences({
    Future<SharedPreferences> Function()? prefsProvider,
  }) {
    return AgeGateRepository(
      store: LegacySharedPreferencesAgeGateStore(prefsProvider: prefsProvider),
    );
  }

  /// Stored age category constants (distinct, never merged).
  static const String categoryChild = 'child';
  static const String categoryTeen = 'teen';
  static const String categoryOlder = 'older';

  /// Persistent storage key for the derived verified age category.
  static const String userAgeCategoryKey = 'graph_color_user_age_category';

  /// Persistent storage key for the age verification schema version.
  static const String userAgeCategoryVersionKey =
      'graph_color_user_age_category_version';

  /// Persistent storage key for the UTC ISO-8601 verification timestamp.
  static const String userAgeCategoryVerifiedAtKey =
      'graph_color_user_age_category_verified_at';

  /// Schema version 3: Neutral Date of Birth screening
  /// (`'child'` 0–12, `'teen'` 13–17, `'older'` 18+) with verification timestamp.
  ///
  /// Any older schema version (including v2 three-choice button selections) is
  /// automatically treated as unverified and purged on read.
  static const int currentSchemaVersion = 3;

  /// Keys that must NEVER be deleted by in-game Reset Progress.
  static const Set<String> protectedKeys = <String>{
    userAgeCategoryKey,
    userAgeCategoryVersionKey,
    userAgeCategoryVerifiedAtKey,
  };

  final AgeGateKeyValueStore _store;

  // Serializes read/write operations to eliminate race conditions.
  Future<dynamic> _operationQueue = Future<void>.value();

  static AgeGateKeyValueStore _createDefaultStore() {
    try {
      return SharedPreferencesAsyncAgeGateStore();
    } on StateError {
      // Headless Flutter test bindings without SharedPreferencesAsyncPlatform
      // fall back to legacy SharedPreferences mock store.
      return LegacySharedPreferencesAgeGateStore();
    }
  }

  Future<T> _synchronized<T>(Future<T> Function() action) {
    final Completer<T> completer = Completer<T>();
    _operationQueue = _operationQueue.then((_) async {
      try {
        final T result = await action();
        completer.complete(result);
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  /// Returns `true` strictly for recognized age categories (`child`, `teen`, `older`).
  static bool isValidCategory(String? category) {
    return category == categoryChild ||
        category == categoryTeen ||
        category == categoryOlder;
  }

  /// Returns `true` if [rawTimestamp] is a non-empty valid ISO-8601 timestamp.
  static bool isValidVerificationTimestamp(String? rawTimestamp) {
    if (rawTimestamp == null) return false;
    final String trimmed = rawTimestamp.trim();
    if (trimmed.isEmpty) return false;
    return DateTime.tryParse(trimmed) != null;
  }

  /// Reads and validates the persisted v3 DOB-derived age category.
  ///
  /// Returns `'child'`, `'teen'`, or `'older'` ONLY when ALL THREE of the
  /// following exist and are valid:
  /// 1. Derived age category (`'child'`, `'teen'`, or `'older'`).
  /// 2. Schema version equal to [currentSchemaVersion] (`3`).
  /// 3. Valid ISO-8601 verification timestamp.
  ///
  /// Automatically purges legacy v2 three-choice entries, orphaned version or
  /// timestamp keys, missing-version or unsupported-version entries, partial
  /// records, and invalid/corrupt values — without touching unrelated game data —
  /// then returns `null` (fail-closed).
  ///
  /// Storage I/O errors propagate to the caller so the UI can block gameplay
  /// and display a localized retry prompt.
  Future<String?> getVerifiedAgeCategory() {
    return _synchronized(() async {
      final String? rawVersion =
          await _store.getString(userAgeCategoryVersionKey);
      final String? category = await _store.getString(userAgeCategoryKey);
      final String? rawVerifiedAt =
          await _store.getString(userAgeCategoryVerifiedAtKey);

      if (category == null) {
        // Purge orphaned metadata keys if present to prevent corrupt state.
        final bool hasOrphanedMetadata = rawVersion != null ||
            rawVerifiedAt != null ||
            await _store.containsKey(userAgeCategoryVersionKey) ||
            await _store.containsKey(userAgeCategoryVerifiedAtKey);
        if (hasOrphanedMetadata) {
          await _purgeKeys();
        }
        return null;
      }

      final int? parsedVersion = int.tryParse(rawVersion ?? '');
      if (parsedVersion == null || parsedVersion != currentSchemaVersion) {
        // Missing, legacy (e.g. v2 three-choice), corrupt, or unsupported schema
        // version -> purge age keys only and require neutral DOB verification.
        await _purgeKeys();
        return null;
      }

      if (!isValidVerificationTimestamp(rawVerifiedAt)) {
        // Missing or corrupt verification timestamp -> partial/corrupt record.
        await _purgeKeys();
        return null;
      }

      if (isValidCategory(category)) {
        return category;
      }

      // Invalid/corrupted category string -> purge & fail closed.
      await _purgeKeys();
      return null;
    });
  }

  /// Returns the persisted UTC ISO-8601 verification timestamp if and only if
  /// the full v3 age verification record is valid; otherwise returns `null`.
  Future<DateTime?> getVerifiedAtTimestamp() {
    return _synchronized(() async {
      final String? rawVersion =
          await _store.getString(userAgeCategoryVersionKey);
      final String? category = await _store.getString(userAgeCategoryKey);
      final String? rawVerifiedAt =
          await _store.getString(userAgeCategoryVerifiedAtKey);

      if (!isValidCategory(category) ||
          int.tryParse(rawVersion ?? '') != currentSchemaVersion ||
          !isValidVerificationTimestamp(rawVerifiedAt)) {
        return null;
      }
      return DateTime.tryParse(rawVerifiedAt!.trim());
    });
  }

  /// Atomically persists [category], a UTC ISO-8601 verification timestamp, and
  /// the [currentSchemaVersion] (`3`) commit marker.
  ///
  /// Raw Date of Birth is NEVER accepted or stored by this method.
  ///
  /// 4-step crash-safe commit order:
  /// 1. Remove version key so partial writes cannot be read as verified.
  /// 2. Write validated derived age category.
  /// 3. Write UTC ISO-8601 verification timestamp.
  /// 4. Write schema version commit marker (`3`).
  ///
  /// If any step fails, rolls back to the previously valid v3 persisted trio
  /// (or purges partial writes) and rethrows so the Age Gate remains locked.
  Future<void> persistAgeCategory(
    String category, {
    DateTime? verifiedAt,
  }) {
    if (!isValidCategory(category)) {
      throw ArgumentError.value(category, 'category', 'Invalid age category');
    }

    final String timestampIso =
        (verifiedAt ?? DateTime.now()).toUtc().toIso8601String();

    return _synchronized(() async {
      final String? previousCategory =
          await _store.getString(userAgeCategoryKey);
      final String? previousVersion =
          await _store.getString(userAgeCategoryVersionKey);
      final String? previousVerifiedAt =
          await _store.getString(userAgeCategoryVerifiedAtKey);

      try {
        // Step 1: Invalidate commit marker first.
        await _store.remove(userAgeCategoryVersionKey);
        // Step 2: Persist derived category (never raw DOB).
        await _store.setString(userAgeCategoryKey, category);
        // Step 3: Persist UTC verification timestamp.
        await _store.setString(userAgeCategoryVerifiedAtKey, timestampIso);
        // Step 4: Commit schema version marker.
        await _store.setString(
          userAgeCategoryVersionKey,
          currentSchemaVersion.toString(),
        );
      } catch (e) {
        debugPrint('[AgeGate] persistAgeCategory failed: $e. Rolling back.');
        await _rollback(
          previousCategory: previousCategory,
          previousVersion: previousVersion,
          previousVerifiedAt: previousVerifiedAt,
        );
        rethrow;
      }
    });
  }

  /// Clears all game progress keys from legacy [SharedPreferences] while
  /// strictly preserving [protectedKeys] (`userAgeCategoryKey`,
  /// `userAgeCategoryVersionKey`, and `userAgeCategoryVerifiedAtKey`).
  ///
  /// Replaces `prefs.clear()` in Reset Progress so resetting gameplay progress
  /// never deletes verified age data or silently creates an adult age state.
  static Future<void> clearGameProgressPreservingAge(
    SharedPreferences prefs,
  ) async {
    final Set<String> keysToRemove = prefs
        .getKeys()
        .where((String key) => !protectedKeys.contains(key))
        .toSet();
    for (final String key in keysToRemove) {
      await prefs.remove(key);
    }
  }

  Future<void> _purgeKeys() async {
    await _store.remove(userAgeCategoryKey);
    await _store.remove(userAgeCategoryVersionKey);
    await _store.remove(userAgeCategoryVerifiedAtKey);
  }

  Future<void> _rollback({
    required String? previousCategory,
    required String? previousVersion,
    required String? previousVerifiedAt,
  }) async {
    try {
      final int? parsedPrevVersion = int.tryParse(previousVersion ?? '');
      if (isValidCategory(previousCategory) &&
          parsedPrevVersion == currentSchemaVersion &&
          isValidVerificationTimestamp(previousVerifiedAt)) {
        await _store.setString(userAgeCategoryKey, previousCategory!);
        await _store.setString(
          userAgeCategoryVerifiedAtKey,
          previousVerifiedAt!,
        );
        await _store.setString(userAgeCategoryVersionKey, previousVersion!);
      } else {
        await _purgeKeys();
      }
    } catch (rollbackError) {
      debugPrint('[AgeGate] Rollback failed: $rollbackError');
      try {
        await _store.remove(userAgeCategoryVersionKey);
      } catch (_) {}
    }
  }
}
