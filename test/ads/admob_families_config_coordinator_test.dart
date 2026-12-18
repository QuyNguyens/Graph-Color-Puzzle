import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:graph_coloring/features/ads/application/admob_families_config_coordinator.dart';
import 'package:graph_coloring/features/age_gate/data/repositories/age_gate_repository.dart';
import 'package:graph_coloring/main.dart';

class _InMemoryStore implements AgeGateKeyValueStore {
  _InMemoryStore([Map<String, String>? initial])
      : data = Map<String, String>.from(initial ?? <String, String>{});

  final Map<String, String> data;

  @override
  Future<bool> containsKey(String key) async => data.containsKey(key);

  @override
  Future<String?> getString(String key) async => data[key];

  @override
  Future<void> remove(String key) async => data.remove(key);

  @override
  Future<void> setString(String key, String value) async => data[key] = value;
}

void main() {
  group('AdMobFamiliesConfigCoordinator', () {
    test('resolveTreatment maps child and teen to child, older to unspecified, unknown/corrupt to child',
        () {
      expect(
        AdMobFamiliesConfigCoordinator.resolveTreatment(
          AgeGateRepository.categoryChild,
        ),
        AgeRestrictedTreatment.child,
      );
      expect(
        AdMobFamiliesConfigCoordinator.resolveTreatment(
          AgeGateRepository.categoryTeen,
        ),
        AgeRestrictedTreatment.child,
      );
      expect(
        AdMobFamiliesConfigCoordinator.resolveTreatment(
          AgeGateRepository.categoryOlder,
        ),
        AgeRestrictedTreatment.unspecified,
      );
      expect(
        AdMobFamiliesConfigCoordinator.resolveTreatment(null),
        AgeRestrictedTreatment.child,
      );
      expect(
        AdMobFamiliesConfigCoordinator.resolveTreatment('corrupt_value'),
        AgeRestrictedTreatment.child,
      );
    });

    test('child category applies CHILD treatment, MaxAdContentRating.g, and NPA AdRequest',
        () async {
      final List<RequestConfiguration> appliedConfigs = <RequestConfiguration>[];
      int initCalls = 0;

      final coordinator = AdMobFamiliesConfigCoordinator(
        platformCheck: () => true,
        configUpdater: (RequestConfiguration config) async {
          appliedConfigs.add(config);
        },
        sdkInitializer: () async {
          initCalls++;
        },
      );

      final result = await coordinator.applyConfiguration(
        ageCategory: AgeGateRepository.categoryChild,
      );

      expect(result.success, isTrue);
      expect(result.appliedTreatment, AgeRestrictedTreatment.child);
      expect(appliedConfigs, hasLength(1));
      expect(appliedConfigs.single.maxAdContentRating, MaxAdContentRating.g);
      expect(
        appliedConfigs.single.ageRestrictedTreatment,
        AgeRestrictedTreatment.child,
      );
      expect(coordinator.buildAdRequest().nonPersonalizedAds, isTrue);
      expect(initCalls, 0);

      expect(await coordinator.initializeMobileAds(), isTrue);
      expect(initCalls, 1);
      expect(coordinator.isReadyForAds, isTrue);
    });

    test('teen category applies CHILD treatment, MaxAdContentRating.g, and NPA AdRequest',
        () async {
      final List<RequestConfiguration> appliedConfigs = <RequestConfiguration>[];

      final coordinator = AdMobFamiliesConfigCoordinator(
        platformCheck: () => true,
        configUpdater: (RequestConfiguration config) async {
          appliedConfigs.add(config);
        },
        sdkInitializer: () async {},
      );

      final result = await coordinator.applyConfiguration(
        ageCategory: AgeGateRepository.categoryTeen,
      );

      expect(result.success, isTrue);
      expect(result.appliedTreatment, AgeRestrictedTreatment.child);
      expect(appliedConfigs.single.maxAdContentRating, MaxAdContentRating.g);
      expect(
        appliedConfigs.single.ageRestrictedTreatment,
        AgeRestrictedTreatment.child,
      );
      expect(coordinator.buildAdRequest().nonPersonalizedAds, isTrue);
    });

    test('older category applies UNSPECIFIED treatment, MaxAdContentRating.g, and standard AdRequest',
        () async {
      final List<RequestConfiguration> appliedConfigs = <RequestConfiguration>[];

      final coordinator = AdMobFamiliesConfigCoordinator(
        platformCheck: () => true,
        configUpdater: (RequestConfiguration config) async {
          appliedConfigs.add(config);
        },
        sdkInitializer: () async {},
      );

      final result = await coordinator.applyConfiguration(
        ageCategory: AgeGateRepository.categoryOlder,
      );

      expect(result.success, isTrue);
      expect(result.appliedTreatment, AgeRestrictedTreatment.unspecified);
      expect(appliedConfigs.single.maxAdContentRating, MaxAdContentRating.g);
      expect(
        appliedConfigs.single.ageRestrictedTreatment,
        AgeRestrictedTreatment.unspecified,
      );
      expect(coordinator.buildAdRequest().nonPersonalizedAds, isNull);
    });

    test('null and corrupt ages fail closed with ZERO MobileAds calls',
        () async {
      int configCalls = 0;
      int initCalls = 0;

      final coordinator = AdMobFamiliesConfigCoordinator(
        platformCheck: () => true,
        configUpdater: (_) async => configCalls++,
        sdkInitializer: () async => initCalls++,
      );

      final nullResult = await coordinator.applyConfiguration(ageCategory: null);
      final corruptResult =
          await coordinator.applyConfiguration(ageCategory: 'invalid');
      final initResult = await coordinator.initializeMobileAds();
      final ensureResult = await coordinator.ensureReadyForAdRequest();

      expect(nullResult.success, isFalse);
      expect(nullResult.appliedTreatment, AgeRestrictedTreatment.child);
      expect(corruptResult.success, isFalse);
      expect(corruptResult.appliedTreatment, AgeRestrictedTreatment.child);
      expect(initResult, isFalse);
      expect(ensureResult, isFalse);
      expect(coordinator.isReadyForAds, isFalse);
      expect(coordinator.buildAdRequest().nonPersonalizedAds, isTrue);
      expect(configCalls, 0);
      expect(initCalls, 0);
    });

    test('configuration failure prevents SDK initialization and supports retry',
        () async {
      int configAttempts = 0;
      int initCalls = 0;
      bool shouldFailConfig = true;

      final coordinator = AdMobFamiliesConfigCoordinator(
        platformCheck: () => true,
        configUpdater: (_) async {
          configAttempts++;
          if (shouldFailConfig) {
            throw Exception('Transient config error');
          }
        },
        sdkInitializer: () async {
          initCalls++;
        },
      );

      final firstResult = await coordinator.applyConfiguration(
        ageCategory: AgeGateRepository.categoryChild,
      );
      expect(firstResult.success, isFalse);
      expect(coordinator.isConfigured, isFalse);

      // Must refuse to initialize when configuration failed
      expect(await coordinator.initializeMobileAds(), isFalse);
      expect(initCalls, 0);
      expect(coordinator.isReadyForAds, isFalse);

      // Transient error resolves -> ensureReadyForAdRequest retries config + init
      shouldFailConfig = false;
      expect(await coordinator.ensureReadyForAdRequest(), isTrue);
      expect(configAttempts, 2);
      expect(initCalls, 1);
      expect(coordinator.isReadyForAds, isTrue);
    });

    test('SDK initialization failure never marks initialized and can retry safely',
        () async {
      int initAttempts = 0;
      bool failInit = true;

      final coordinator = AdMobFamiliesConfigCoordinator(
        platformCheck: () => true,
        configUpdater: (_) async {},
        sdkInitializer: () async {
          initAttempts++;
          if (failInit) {
            throw Exception('SDK init error');
          }
        },
      );

      final configResult = await coordinator.applyConfiguration(
        ageCategory: AgeGateRepository.categoryOlder,
      );
      expect(configResult.success, isTrue);

      expect(await coordinator.initializeMobileAds(), isFalse);
      expect(coordinator.isMobileAdsInitialized, isFalse);
      expect(coordinator.isReadyForAds, isFalse);

      failInit = false;
      expect(await coordinator.ensureReadyForAdRequest(), isTrue);
      expect(initAttempts, 2);
      expect(coordinator.isMobileAdsInitialized, isTrue);
      expect(coordinator.isReadyForAds, isTrue);
    });

    test('concurrent initializeMobileAds calls coalesce into a single SDK call',
        () async {
      final Completer<void> initCompleter = Completer<void>();
      int initCalls = 0;

      final coordinator = AdMobFamiliesConfigCoordinator(
        platformCheck: () => true,
        configUpdater: (_) async {},
        sdkInitializer: () {
          initCalls++;
          return initCompleter.future;
        },
      );

      await coordinator.applyConfiguration(
        ageCategory: AgeGateRepository.categoryChild,
      );

      final f1 = coordinator.initializeMobileAds();
      final f2 = coordinator.initializeMobileAds();
      final f3 = coordinator.initializeMobileAds();

      initCompleter.complete();

      final results = await Future.wait<bool>(<Future<bool>>[f1, f2, f3]);
      expect(results, <bool>[true, true, true]);
      expect(initCalls, 1);
    });

    test('invalidateUnverifiedState clears verified state and increments configGeneration',
        () async {
      final coordinator = AdMobFamiliesConfigCoordinator(
        platformCheck: () => true,
        configUpdater: (_) async {},
        sdkInitializer: () async {},
      );

      await coordinator.applyConfiguration(
        ageCategory: AgeGateRepository.categoryOlder,
      );
      await coordinator.initializeMobileAds();
      expect(coordinator.isReadyForAds, isTrue);
      final int genBefore = coordinator.configGeneration;

      coordinator.invalidateUnverifiedState();

      expect(coordinator.hasVerifiedAgeCategory, isFalse);
      expect(coordinator.isConfigured, isFalse);
      expect(coordinator.isReadyForAds, isFalse);
      expect(coordinator.configGeneration, greaterThan(genBefore));
      expect(coordinator.buildAdRequest().nonPersonalizedAds, isTrue);
    });

    test('default SDK initialization timeout is 12 seconds and slow init within timeout succeeds',
        () async {
      expect(
        AdMobFamiliesConfigCoordinator.defaultSdkInitTimeout,
        const Duration(seconds: 12),
      );

      final coordinator = AdMobFamiliesConfigCoordinator(
        platformCheck: () => true,
        configUpdater: (_) async {},
        sdkInitializer: () => Future<void>.delayed(
          const Duration(milliseconds: 60),
        ),
      );

      await coordinator.applyConfiguration(
        ageCategory: AgeGateRepository.categoryChild,
      );

      expect(await coordinator.initializeMobileAds(), isTrue);
      expect(coordinator.isMobileAdsInitialized, isTrue);
      expect(coordinator.isReadyForAds, isTrue);
    });

    test('timeout followed by late native completion prevents duplicate native init',
        () async {
      final Completer<void> nativeInitCompleter = Completer<void>();
      int nativeInitCalls = 0;

      final coordinator = AdMobFamiliesConfigCoordinator(
        platformCheck: () => true,
        sdkInitTimeout: const Duration(milliseconds: 30),
        configUpdater: (_) async {},
        sdkInitializer: () {
          nativeInitCalls++;
          return nativeInitCompleter.future;
        },
      );

      await coordinator.applyConfiguration(
        ageCategory: AgeGateRepository.categoryChild,
      );

      // First call times out -> fails closed while native init keeps running
      expect(await coordinator.initializeMobileAds(), isFalse);
      expect(coordinator.isMobileAdsInitialized, isFalse);
      expect(coordinator.isReadyForAds, isFalse);
      expect(coordinator.isInitializingMobileAds, isTrue);
      expect(nativeInitCalls, 1);

      // Original native future completes late (no generation change)
      nativeInitCompleter.complete();
      await Future<void>.delayed(Duration.zero);

      expect(coordinator.isMobileAdsInitialized, isTrue);
      expect(coordinator.isReadyForAds, isTrue);
      expect(coordinator.isInitializingMobileAds, isFalse);

      // Subsequent retry returns true immediately with ZERO duplicate native calls
      expect(await coordinator.ensureReadyForAdRequest(), isTrue);
      expect(nativeInitCalls, 1);
    });

    test('retry while timed-out native init is still in flight reuses single-flight future without duplicate call',
        () async {
      final Completer<void> nativeInitCompleter = Completer<void>();
      int nativeInitCalls = 0;

      final coordinator = AdMobFamiliesConfigCoordinator(
        platformCheck: () => true,
        sdkInitTimeout: const Duration(milliseconds: 30),
        configUpdater: (_) async {},
        sdkInitializer: () {
          nativeInitCalls++;
          return nativeInitCompleter.future;
        },
      );

      await coordinator.applyConfiguration(
        ageCategory: AgeGateRepository.categoryTeen,
      );

      // Caller 1 times out while native init is still pending
      expect(await coordinator.initializeMobileAds(), isFalse);
      expect(nativeInitCalls, 1);

      // Caller 2 retries while native init is still in flight -> shares same future
      final Future<bool> retryFuture = coordinator.ensureReadyForAdRequest();
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(nativeInitCalls, 1);

      nativeInitCompleter.complete();
      expect(await retryFuture, isTrue);
      expect(coordinator.isReadyForAds, isTrue);
      expect(nativeInitCalls, 1);
    });

    test('late native completion after timeout cannot overwrite a newer or invalidated configuration generation',
        () async {
      final Completer<void> nativeInitCompleter = Completer<void>();

      final coordinator = AdMobFamiliesConfigCoordinator(
        platformCheck: () => true,
        sdkInitTimeout: const Duration(milliseconds: 25),
        configUpdater: (_) async {},
        sdkInitializer: () => nativeInitCompleter.future,
      );

      await coordinator.applyConfiguration(
        ageCategory: AgeGateRepository.categoryChild,
      );
      expect(await coordinator.initializeMobileAds(), isFalse);

      // Invalidate verified age state (bumps configGeneration, clears verified age)
      coordinator.invalidateUnverifiedState();
      final int invalidatedGen = coordinator.configGeneration;

      // Late native completion from generation 1 arrives
      nativeInitCompleter.complete();
      await Future<void>.delayed(Duration.zero);

      expect(coordinator.configGeneration, invalidatedGen);
      expect(coordinator.hasVerifiedAgeCategory, isFalse);
      expect(coordinator.isConfigured, isFalse);
      expect(coordinator.isMobileAdsInitialized, isFalse);
      expect(coordinator.isReadyForAds, isFalse);
    });

    test('late native error after timeout clears single-flight slot and allows clean retry',
        () async {
      final Completer<void> firstInit = Completer<void>();
      int nativeInitCalls = 0;

      final coordinator = AdMobFamiliesConfigCoordinator(
        platformCheck: () => true,
        sdkInitTimeout: const Duration(milliseconds: 25),
        configUpdater: (_) async {},
        sdkInitializer: () {
          nativeInitCalls++;
          if (nativeInitCalls == 1) {
            return firstInit.future;
          }
          return Future<void>.value();
        },
      );

      await coordinator.applyConfiguration(
        ageCategory: AgeGateRepository.categoryOlder,
      );
      expect(await coordinator.initializeMobileAds(), isFalse);

      // Late error arrives on first native future -> absorbed safely, slot freed
      firstInit.completeError(Exception('Late native init error'));
      await Future<void>.delayed(Duration.zero);

      expect(coordinator.isMobileAdsInitialized, isFalse);
      expect(coordinator.isInitializingMobileAds, isFalse);

      // Clean retry invokes second native call and succeeds
      expect(await coordinator.ensureReadyForAdRequest(), isTrue);
      expect(nativeInitCalls, 2);
      expect(coordinator.isReadyForAds, isTrue);
    });
  });

  group('Non-blocking startup (bootstrapAgeAndAdMob)', () {
    test('applies RequestConfiguration before starting init and returns without blocking on slow SDK init',
        () async {
      final List<String> events = <String>[];
      final Completer<void> slowSdkInit = Completer<void>();

      final repo = AgeGateRepository(
        store: _InMemoryStore(<String, String>{
          AgeGateRepository.userAgeCategoryKey: AgeGateRepository.categoryChild,
          AgeGateRepository.userAgeCategoryVersionKey: '3',
          AgeGateRepository.userAgeCategoryVerifiedAtKey:
              '2026-06-15T10:30:00.000Z',
        }),
      );

      final coordinator = AdMobFamiliesConfigCoordinator(
        platformCheck: () => true,
        configUpdater: (RequestConfiguration config) async {
          events.add('config:${config.ageRestrictedTreatment}:${config.maxAdContentRating}');
        },
        sdkInitializer: () {
          events.add('sdk_init_start');
          return slowSdkInit.future.then((_) => events.add('sdk_init_done'));
        },
      );

      await bootstrapAgeAndAdMob(
        ageGateRepository: repo,
        coordinator: coordinator,
      );
      events.add('runApp_reached');

      // Configuration completed before SDK init began, AND runApp was reached
      // without waiting for slowSdkInit to finish.
      expect(coordinator.isConfigured, isTrue);
      expect(coordinator.isMobileAdsInitialized, isFalse);
      expect(coordinator.isInitializingMobileAds, isTrue);
      expect(coordinator.isReadyForAds, isFalse);
      expect(
        events,
        <String>[
          'config:${AgeRestrictedTreatment.child}:${MaxAdContentRating.g}',
          'sdk_init_start',
          'runApp_reached',
        ],
      );

      // Concurrent ensureReadyForAdRequest joins the existing in-flight init
      final Future<bool> readyFuture = coordinator.ensureReadyForAdRequest();
      slowSdkInit.complete();
      expect(await readyFuture, isTrue);
      expect(coordinator.isReadyForAds, isTrue);
      expect(events.last, 'sdk_init_done');
    });

    test('does not start SDK init if age is missing or configuration fails',
        () async {
      int configCalls = 0;
      int initCalls = 0;

      final emptyRepo = AgeGateRepository(store: _InMemoryStore());
      final coordinator1 = AdMobFamiliesConfigCoordinator(
        platformCheck: () => true,
        configUpdater: (_) async => configCalls++,
        sdkInitializer: () async => initCalls++,
      );

      await bootstrapAgeAndAdMob(
        ageGateRepository: emptyRepo,
        coordinator: coordinator1,
      );
      expect(configCalls, 0);
      expect(initCalls, 0);

      final validRepo = AgeGateRepository(
        store: _InMemoryStore(<String, String>{
          AgeGateRepository.userAgeCategoryKey: AgeGateRepository.categoryOlder,
          AgeGateRepository.userAgeCategoryVersionKey: '3',
          AgeGateRepository.userAgeCategoryVerifiedAtKey:
              '2026-06-15T10:30:00.000Z',
        }),
      );
      final coordinator2 = AdMobFamiliesConfigCoordinator(
        platformCheck: () => true,
        configUpdater: (_) async => throw Exception('Config failed'),
        sdkInitializer: () async => initCalls++,
      );

      await bootstrapAgeAndAdMob(
        ageGateRepository: validRepo,
        coordinator: coordinator2,
      );
      expect(initCalls, 0);
      expect(coordinator2.isReadyForAds, isFalse);
    });

    test('invalidates legacy v2 three-choice adult record and performs zero SDK calls at startup',
        () async {
      int configCalls = 0;
      int initCalls = 0;

      final legacyStore = _InMemoryStore(<String, String>{
        AgeGateRepository.userAgeCategoryKey: AgeGateRepository.categoryOlder,
        AgeGateRepository.userAgeCategoryVersionKey: '2',
      });
      final legacyRepo = AgeGateRepository(store: legacyStore);
      final coordinator = AdMobFamiliesConfigCoordinator(
        platformCheck: () => true,
        configUpdater: (_) async => configCalls++,
        sdkInitializer: () async => initCalls++,
      );

      await bootstrapAgeAndAdMob(
        ageGateRepository: legacyRepo,
        coordinator: coordinator,
      );

      expect(configCalls, 0);
      expect(initCalls, 0);
      expect(coordinator.hasVerifiedAgeCategory, isFalse);
      expect(coordinator.isReadyForAds, isFalse);
      expect(legacyStore.data, isEmpty);
    });
  });
}
