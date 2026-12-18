import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../../age_gate/data/repositories/age_gate_repository.dart';

/// Resolution status of the neutral age verification screening.
enum AgeVerificationStatus {
  /// Resolving persisted age verification from local storage.
  loading,

  /// A valid v3 DOB-derived age category (`'child'`, `'teen'`, or `'older'`) is verified.
  verified,

  /// No valid age category exists (fresh install or corrupt data purged).
  requiresSelection,

  /// Storage read/write failed; gameplay and ads stay blocked until retry succeeds.
  storageError,
}

/// Structured outcome of applying Google Play Families AdMob [RequestConfiguration].
@immutable
class AdMobConfigResult {
  const AdMobConfigResult({
    required this.success,
    required this.appliedTreatment,
    required this.ageCategory,
    this.errorMessage,
  });

  /// True only if [MobileAds.instance.updateRequestConfiguration] completed
  /// without exception or timeout and was not superseded by a newer update.
  final bool success;

  /// The [AgeRestrictedTreatment] resolved for [ageCategory].
  final AgeRestrictedTreatment appliedTreatment;

  /// The normalized verified age category (`'child'`, `'teen'`, `'older'`, or `null`).
  final String? ageCategory;

  /// Diagnostic details if [success] is false.
  final String? errorMessage;
}

/// Fail-closed, serialized coordinator for Google Play Families AdMob
/// configuration and SDK initialization lifecycle.
///
/// Strict initialization sequence:
/// 1. Read and verify stored age (`'child'`, `'teen'`, or `'older'`).
/// 2. If age is missing, invalid, or corrupt, do NOT configure or initialize AdMob.
/// 3. Apply [RequestConfiguration] (`MaxAdContentRating.g` + resolved treatment).
/// 4. Wait for configuration success (no silent success on exception/timeout).
/// 5. Initialize [MobileAds.instance.initialize] once (single-flight, 12s caller timeout).
/// 6. Only then permit [RewardedAd.load] and ad display.
class AdMobFamiliesConfigCoordinator {
  AdMobFamiliesConfigCoordinator({
    Future<void> Function(RequestConfiguration config)? configUpdater,
    Future<void> Function()? sdkInitializer,
    bool Function()? platformCheck,
    this.sdkInitTimeout = defaultSdkInitTimeout,
  })  : _configUpdater = configUpdater ?? _defaultConfigUpdater,
        _sdkInitializer = sdkInitializer ?? _defaultSdkInitializer,
        _platformCheck = platformCheck ?? _defaultPlatformCheck;

  /// Default timeout for awaiting native `MobileAds.instance.initialize()`.
  /// Accommodates cold Dynamite/WebView loading (typically 4–6s on Android)
  /// while keeping callers fail-closed if initialization hangs.
  static const Duration defaultSdkInitTimeout = Duration(seconds: 12);

  /// Process-wide singleton coordinator used by startup, Age Gate, and ad services.
  static final AdMobFamiliesConfigCoordinator instance =
      AdMobFamiliesConfigCoordinator();

  static bool _defaultPlatformCheck() =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static Future<void> _defaultConfigUpdater(RequestConfiguration config) async {
    await MobileAds.instance
        .updateRequestConfiguration(config)
        .timeout(const Duration(seconds: 3));
  }

  /// Calls native `MobileAds.instance.initialize()` without an internal timeout.
  ///
  /// Timeout handling is performed by [AdMobFamiliesConfigCoordinator] around the
  /// tracked single-flight native future so that:
  /// - Callers fail closed if initialization exceeds [_sdkInitTimeout].
  /// - A late native completion after timeout is safely observed without
  ///   triggering a duplicate native initialization call.
  static Future<void> _defaultSdkInitializer() async {
    await MobileAds.instance.initialize();
  }

  final Future<void> Function(RequestConfiguration config) _configUpdater;
  final Future<void> Function() _sdkInitializer;
  final bool Function() _platformCheck;
  final Duration sdkInitTimeout;

  bool _isConfigured = false;
  bool _isMobileAdsInitialized = false;
  String? _targetAgeCategory;
  AgeRestrictedTreatment _appliedTreatment = AgeRestrictedTreatment.child;
  int _configGeneration = 0;
  Future<AdMobConfigResult>? _inFlightUpdate;

  // Single-flight wrapper around the underlying native MobileAds.initialize() call.
  // Intentionally NOT cleared on caller timeout so retries coalesce onto the
  // existing native future and late completions are tracked safely.
  Future<bool>? _nativeInitOutcome;
  int? _nativeInitGeneration;

  /// Whether a valid v3 DOB-derived age category (`'child'`, `'teen'`, or `'older'`) is verified.
  bool get hasVerifiedAgeCategory =>
      AgeGateRepository.isValidCategory(_targetAgeCategory);

  /// Whether the latest target age category has been confirmed applied to AdMob.
  bool get isConfigured => _isConfigured;

  /// Whether [MobileAds.instance.initialize] has completed after configuration.
  bool get isMobileAdsInitialized => _isMobileAdsInitialized;

  /// Whether a single-flight native SDK initialization is currently in flight.
  bool get isInitializingMobileAds => _nativeInitOutcome != null;

  /// Whether age is verified, Families configuration succeeded, and SDK initialization completed.
  bool get isReadyForAds =>
      hasVerifiedAgeCategory && _isConfigured && _isMobileAdsInitialized;

  /// Monotonically increasing generation counter invalidating stale cached ads.
  int get configGeneration => _configGeneration;

  /// Latest verified age category (`'child'`, `'teen'`, `'older'`, or `null`).
  String? get targetAgeCategory => _targetAgeCategory;

  /// Last successfully resolved [AgeRestrictedTreatment].
  AgeRestrictedTreatment get appliedTreatment => _appliedTreatment;

  /// Maps stored DOB-derived age categories to [AgeRestrictedTreatment].
  ///
  /// - `'child'` (0–12) -> [AgeRestrictedTreatment.child]
  /// - `'teen'` (13–17) -> [AgeRestrictedTreatment.child]
  /// - `'older'` (18+) -> [AgeRestrictedTreatment.unspecified]
  /// - `null` / corrupt / unknown -> [AgeRestrictedTreatment.child] (and fail-closed)
  static AgeRestrictedTreatment resolveTreatment(String? ageCategory) {
    switch (ageCategory) {
      case AgeGateRepository.categoryOlder:
        return AgeRestrictedTreatment.unspecified;
      case AgeGateRepository.categoryTeen:
      case AgeGateRepository.categoryChild:
      default:
        return AgeRestrictedTreatment.child;
    }
  }

  /// Builds an [AdRequest] matching the active verified age category.
  ///
  /// - `'older'` (18+) with [AgeRestrictedTreatment.unspecified]: standard `const AdRequest()`.
  /// - `'child'`, `'teen'`, or unknown/unverified: `const AdRequest(nonPersonalizedAds: true)`
  ///   as defense-in-depth alongside [AgeRestrictedTreatment.child] and [MaxAdContentRating.g].
  ///
  /// Note: `nonPersonalizedAds: true` alone does NOT guarantee AAID suppression;
  /// it complements [AgeRestrictedTreatment.child] and runtime verification on device.
  AdRequest buildAdRequest() {
    if (_targetAgeCategory == AgeGateRepository.categoryOlder &&
        _appliedTreatment == AgeRestrictedTreatment.unspecified) {
      return const AdRequest();
    }
    return const AdRequest(nonPersonalizedAds: true);
  }

  /// Applies [RequestConfiguration] serialized against any in-flight update.
  ///
  /// If [ageCategory] is `null` or invalid, clears verified target state, keeps
  /// [_isConfigured] `false`, and performs ZERO MobileAds SDK calls (fail-closed).
  Future<AdMobConfigResult> applyConfiguration({String? ageCategory}) {
    final int generation = ++_configGeneration;
    final String? verifiedCategory =
        AgeGateRepository.isValidCategory(ageCategory) ? ageCategory : null;
    _targetAgeCategory = verifiedCategory;
    _isConfigured = false;

    final AgeRestrictedTreatment treatment = resolveTreatment(verifiedCategory);
    final Future<AdMobConfigResult>? previous = _inFlightUpdate;

    final Future<AdMobConfigResult> current = () async {
      if (previous != null) {
        try {
          await previous;
        } catch (_) {
          // Prior failure does not block a newer configuration update.
        }
      }

      if (generation != _configGeneration) {
        return AdMobConfigResult(
          success: false,
          appliedTreatment: treatment,
          ageCategory: verifiedCategory,
          errorMessage: 'Superseded by a newer age configuration update',
        );
      }

      if (verifiedCategory == null) {
        _appliedTreatment = AgeRestrictedTreatment.child;
        _isConfigured = false;
        return const AdMobConfigResult(
          success: false,
          appliedTreatment: AgeRestrictedTreatment.child,
          ageCategory: null,
          errorMessage: 'Age category is unknown or unverified',
        );
      }

      if (!_platformCheck()) {
        return AdMobConfigResult(
          success: false,
          appliedTreatment: treatment,
          ageCategory: verifiedCategory,
          errorMessage: 'Platform not supported for mobile ads',
        );
      }

      try {
        await _configUpdater(
          RequestConfiguration(
            maxAdContentRating: MaxAdContentRating.g,
            ageRestrictedTreatment: treatment,
          ),
        );

        if (generation != _configGeneration) {
          return AdMobConfigResult(
            success: false,
            appliedTreatment: treatment,
            ageCategory: verifiedCategory,
            errorMessage: 'Superseded during configuration apply',
          );
        }

        _appliedTreatment = treatment;
        _isConfigured = true;
        return AdMobConfigResult(
          success: true,
          appliedTreatment: treatment,
          ageCategory: verifiedCategory,
        );
      } catch (e) {
        debugPrint('[AdMob] RequestConfiguration update error: $e');
        if (generation == _configGeneration) {
          _isConfigured = false;
        }
        return AdMobConfigResult(
          success: false,
          appliedTreatment: treatment,
          ageCategory: verifiedCategory,
          errorMessage: e.toString(),
        );
      }
    }();

    _inFlightUpdate = current;
    current.whenComplete(() {
      if (identical(_inFlightUpdate, current)) {
        _inFlightUpdate = null;
      }
    });
    return current;
  }

  /// Starts the single-flight native initialization future or reuses the
  /// existing in-flight native future if one is already running (including
  /// after an earlier caller timed out).
  Future<bool> _startOrReuseNativeInit(int verifiedGeneration) {
    if (_nativeInitOutcome != null) {
      // Caller has already verified age and applied RequestConfiguration for
      // verifiedGeneration; bind the in-flight native init to this generation.
      _nativeInitGeneration = verifiedGeneration;
      return _nativeInitOutcome!;
    }

    _nativeInitGeneration = verifiedGeneration;
    late final Future<bool> outcome;
    outcome = () async {
      try {
        await _sdkInitializer();
        if (!identical(_nativeInitOutcome, outcome)) {
          return false;
        }
        // Only mark SDK initialized if the configuration generation has not
        // been superseded or invalidated while native init was in flight.
        if (_nativeInitGeneration == _configGeneration &&
            hasVerifiedAgeCategory &&
            _isConfigured) {
          _isMobileAdsInitialized = true;
          return true;
        }
        return false;
      } catch (e) {
        debugPrint('[AdMob] MobileAds initialization error: $e');
        return false;
      } finally {
        if (identical(_nativeInitOutcome, outcome)) {
          _nativeInitOutcome = null;
          _nativeInitGeneration = null;
        }
      }
    }();

    _nativeInitOutcome = outcome;
    return outcome;
  }

  /// Initializes Google Mobile Ads SDK once, strictly AFTER an age category is
  /// verified AND [RequestConfiguration] has succeeded.
  ///
  /// - Concurrent callers share the same single-flight native initialization.
  /// - Callers fail closed (`false`) if initialization exceeds [_sdkInitTimeout].
  /// - The underlying native future remains tracked across timeouts so retries
  ///   never trigger duplicate native initialization and late completions are
  ///   safely observed without overwriting a newer/invalidated generation.
  /// - Never marks initialization as succeeded inside a catch block.
  Future<bool> initializeMobileAds() async {
    if (_inFlightUpdate != null) {
      await _inFlightUpdate;
    }

    if (!hasVerifiedAgeCategory) {
      debugPrint(
        '[AdMob] Skipping MobileAds.initialize(): Age category not verified.',
      );
      return false;
    }

    if (!_isConfigured) {
      debugPrint(
        '[AdMob] Skipping MobileAds.initialize(): RequestConfiguration not applied.',
      );
      return false;
    }

    if (_isMobileAdsInitialized) return true;
    if (!_platformCheck()) return false;

    final int generationAtStart = _configGeneration;
    final Future<bool> outcome = _startOrReuseNativeInit(generationAtStart);

    try {
      final bool completed = await outcome.timeout(sdkInitTimeout);
      if (!completed) return false;
      return generationAtStart == _configGeneration && isReadyForAds;
    } on TimeoutException catch (e) {
      debugPrint(
        '[AdMob] MobileAds initialization timed out after '
        '${sdkInitTimeout.inSeconds}s (single-flight native init continues in background): $e',
      );
      return false;
    }
  }

  /// Ensures age verification, Families configuration, and SDK initialization
  /// are all complete before allowing any ad request.
  ///
  /// Fails closed (`false`) without touching MobileAds when age is unknown.
  /// Awaits any existing in-flight configuration or initialization, and safely
  /// retries after transient failures without duplicate native initialization.
  Future<bool> ensureReadyForAdRequest() async {
    if (!_platformCheck()) return false;

    if (_inFlightUpdate != null) {
      await _inFlightUpdate;
    }

    if (!hasVerifiedAgeCategory) {
      debugPrint('[AdMob] Blocking ad request: Age category not verified.');
      return false;
    }

    if (!_isConfigured) {
      final AdMobConfigResult retryResult =
          await applyConfiguration(ageCategory: _targetAgeCategory);
      if (!retryResult.success) {
        return false;
      }
    }

    if (!_isMobileAdsInitialized) {
      final bool initialized = await initializeMobileAds();
      if (!initialized) {
        return false;
      }
    }

    return isReadyForAds;
  }

  /// Invalidates in-memory verified state if persistent verification is missing
  /// or erased, preventing an in-memory verified state from remaining active.
  void invalidateUnverifiedState() {
    _configGeneration++;
    _targetAgeCategory = null;
    _isConfigured = false;
    _appliedTreatment = AgeRestrictedTreatment.child;
  }

  /// Resets coordinator state for isolated unit tests.
  @visibleForTesting
  void resetForTesting() {
    _isConfigured = false;
    _isMobileAdsInitialized = false;
    _targetAgeCategory = null;
    _appliedTreatment = AgeRestrictedTreatment.child;
    _configGeneration = 0;
    _inFlightUpdate = null;
    _nativeInitOutcome = null;
    _nativeInitGeneration = null;
  }
}
