import 'package:flutter/foundation.dart';

/// Centralized configuration for Google AdMob in Graph Color Puzzle.
///
/// Keeps all AdMob App IDs and Ad Unit IDs in one place.
/// - Android App ID uses Graph Color Puzzle's actual AdMob App ID.
/// - Production Rewarded Ad Unit ID uses Graph Color Puzzle's official AdMob
///   Rewarded Ad Unit ID (`--dart-define=ADMOB_ENV_PRODUCTION=true`).
/// - Debug/testing builds default to Google's official sample test Rewarded
///   Ad Unit ID so local testing never serves live production ads.
/// - Production / release builds enforce a fail-closed guard that rejects
///   Google sample IDs, missing/placeholder IDs, and malformed IDs.
class AdMobConfig {
  const AdMobConfig._();

  /// Prefix shared by all Google official sample/test AdMob IDs.
  static const String googleSamplePublisherPrefix = 'ca-app-pub-3940256099942544';

  /// Official Google-provided sample Android App ID (debug/testing only).
  static const String testAndroidAppId =
      'ca-app-pub-3940256099942544~3347511713';

  /// Official Google-provided sample Android Rewarded Ad Unit ID (debug/testing only).
  static const String testRewardedAdUnitId =
      'ca-app-pub-3940256099942544/5224354917';

  /// Official Google-provided sample iOS Rewarded Ad Unit ID (debug/testing only).
  static const String testIosRewardedAdUnitId =
      'ca-app-pub-3940256099942544/1712485313';

  /// Placeholder marker indicating a production ID has not yet been supplied.
  static const String unconfiguredRewardedUnitPlaceholder =
      'YOUR_PROD_REWARDED_AD_UNIT_ID';

  /// Actual Graph Color Puzzle Android AdMob App ID.
  static const String prodAndroidAppId =
      'ca-app-pub-6862764122449806~6841706408';

  /// Official Graph Color Puzzle Production Android Rewarded Ad Unit ID.
  ///
  /// Can still be overridden at build time via
  /// `--dart-define=ADMOB_REWARDED_AD_UNIT_ID=...` when
  /// `--dart-define=ADMOB_ENV_PRODUCTION=true` is set.
  static const String prodRewardedAdUnitId =
      'ca-app-pub-6862764122449806/5506901440';

  /// Compile-time flag enabling production AdMob mode:
  /// `--dart-define=ADMOB_ENV_PRODUCTION=true`.
  static const bool isProductionEnvironment = bool.fromEnvironment(
    'ADMOB_ENV_PRODUCTION',
  );

  static const String _envAndroidAppId = String.fromEnvironment(
    'ADMOB_ANDROID_APP_ID',
  );

  static const String _envRewardedAdUnitId = String.fromEnvironment(
    'ADMOB_REWARDED_AD_UNIT_ID',
  );

  static final RegExp _adMobAppIdPattern = RegExp(r'^ca-app-pub-\d+~\d+$');
  static final RegExp _adMobAdUnitIdPattern = RegExp(r'^ca-app-pub-\d+/\d+$');

  /// Returns `true` if [id] is a Google official sample/test AdMob identifier.
  static bool isGoogleSampleId(String? id) {
    if (id == null) return false;
    return id.trim().startsWith(googleSamplePublisherPrefix);
  }

  /// Returns `true` if [id] is missing, blank, or an unconfigured placeholder.
  static bool isUnconfiguredPlaceholder(String? id) {
    if (id == null) return true;
    final String trimmed = id.trim();
    return trimmed.isEmpty ||
        trimmed == unconfiguredRewardedUnitPlaceholder ||
        trimmed.startsWith('YOUR_');
  }

  /// Returns `true` if [id] matches the AdMob App ID format (`ca-app-pub-<pub>~<app>`).
  static bool isValidAdMobAppId(String? id) {
    if (id == null) return false;
    return _adMobAppIdPattern.hasMatch(id.trim());
  }

  /// Returns `true` if [id] matches the AdMob Ad Unit ID format (`ca-app-pub-<pub>/<unit>`).
  static bool isValidAdMobAdUnitId(String? id) {
    if (id == null) return false;
    return _adMobAdUnitIdPattern.hasMatch(id.trim());
  }

  /// True when a release build was compiled without `ADMOB_ENV_PRODUCTION=true`.
  static bool get isReleaseMisconfigured =>
      kReleaseMode && !isProductionEnvironment;

  /// Resolves the Android App ID with explicit parameters for deterministic testing.
  static String resolveAndroidAppId({
    required bool isReleaseMode,
    required bool isProductionEnv,
    String? envAppIdOverride,
    String? prodAppIdOverride,
  }) {
    final String envCandidate = (envAppIdOverride ?? _envAndroidAppId).trim();
    final String prodCandidate = (prodAppIdOverride ?? prodAndroidAppId).trim();

    if (isProductionEnv) {
      final String candidate =
          envCandidate.isNotEmpty ? envCandidate : prodCandidate;
      if (isUnconfiguredPlaceholder(candidate)) {
        throw StateError(
          'AdMob Production Android App ID is missing. '
          'Set AdMobConfig.prodAndroidAppId or pass --dart-define=ADMOB_ANDROID_APP_ID=...',
        );
      }
      if (isGoogleSampleId(candidate)) {
        throw StateError(
          'Refusing to use Google sample AdMob Android App ID ($candidate) in production mode.',
        );
      }
      if (!isValidAdMobAppId(candidate)) {
        throw StateError(
          'Invalid AdMob Production Android App ID format ($candidate).',
        );
      }
      return candidate;
    }

    if (isReleaseMode) {
      throw StateError(
        'Release build attempted without --dart-define=ADMOB_ENV_PRODUCTION=true. '
        'Refusing to run release build without explicit production AdMob configuration.',
      );
    }

    if (!isUnconfiguredPlaceholder(envCandidate)) {
      return envCandidate;
    }
    return prodCandidate.isNotEmpty ? prodCandidate : testAndroidAppId;
  }

  /// Resolves the Android Rewarded Ad Unit ID with explicit parameters for deterministic testing.
  ///
  /// - In debug/testing (`!isReleaseMode && !isProductionEnv`), preserves Google's
  ///   sample Rewarded Ad Unit ID (`ca-app-pub-3940256099942544/5224354917`)
  ///   unless explicitly overridden via `--dart-define=ADMOB_REWARDED_AD_UNIT_ID`.
  /// - In production (`isProductionEnv`) or release builds (`isReleaseMode`),
  ///   strictly rejects Google sample IDs, missing/placeholder IDs, and invalid formats.
  static String resolveRewardedAdUnitId({
    required bool isReleaseMode,
    required bool isProductionEnv,
    String? envUnitIdOverride,
    String? prodUnitIdOverride,
  }) {
    final String envCandidate =
        (envUnitIdOverride ?? _envRewardedAdUnitId).trim();
    final String prodCandidate =
        (prodUnitIdOverride ?? prodRewardedAdUnitId).trim();

    if (isProductionEnv) {
      final String candidate =
          envCandidate.isNotEmpty ? envCandidate : prodCandidate;
      if (isUnconfiguredPlaceholder(candidate)) {
        throw StateError(
          'AdMob Production Rewarded Ad Unit ID has not been supplied. '
          'Set AdMobConfig.prodRewardedAdUnitId or pass --dart-define=ADMOB_REWARDED_AD_UNIT_ID=...',
        );
      }
      if (isGoogleSampleId(candidate)) {
        throw StateError(
          'Refusing to use Google sample Rewarded Ad Unit ID ($candidate) in production mode.',
        );
      }
      if (!isValidAdMobAdUnitId(candidate)) {
        throw StateError(
          'Invalid AdMob Production Rewarded Ad Unit ID format ($candidate).',
        );
      }
      return candidate;
    }

    if (isReleaseMode) {
      throw StateError(
        'Release build attempted without --dart-define=ADMOB_ENV_PRODUCTION=true. '
        'Refusing to ship Google sample Rewarded Ad Unit ID in a release build.',
      );
    }

    if (!isUnconfiguredPlaceholder(envCandidate)) {
      return envCandidate;
    }
    return testRewardedAdUnitId;
  }

  /// Active Android App ID for the current build configuration.
  static String get androidAppId => resolveAndroidAppId(
        isReleaseMode: kReleaseMode,
        isProductionEnv: isProductionEnvironment,
      );

  /// Active Android Rewarded Ad Unit ID for the current build configuration.
  ///
  /// Throws [StateError] in release or production mode if a valid non-sample
  /// production Rewarded Ad Unit ID has not been supplied.
  static String get rewardedAdUnitId => resolveRewardedAdUnitId(
        isReleaseMode: kReleaseMode,
        isProductionEnv: isProductionEnvironment,
      );

  /// Active iOS Rewarded Ad Unit ID (fallback for iOS development).
  static String get iosRewardedAdUnitId {
    if (isProductionEnvironment || kReleaseMode) {
      return rewardedAdUnitId;
    }
    return testIosRewardedAdUnitId;
  }
}
