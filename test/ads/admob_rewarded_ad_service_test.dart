import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:graph_coloring/features/ads/application/admob_families_config_coordinator.dart';
import 'package:graph_coloring/features/ads/data/services/admob_rewarded_ad_service.dart';
import 'package:graph_coloring/features/ads/domain/services/admob_config.dart';
import 'package:graph_coloring/features/ads/domain/services/rewarded_ad_service.dart';
import 'package:graph_coloring/features/age_gate/data/repositories/age_gate_repository.dart';

class _FakeRewardedAd extends Fake implements RewardedAd {
  _FakeRewardedAd({this.onShow});

  final Future<void> Function(
    _FakeRewardedAd ad,
    OnUserEarnedRewardCallback onUserEarnedReward,
  )? onShow;

  @override
  FullScreenContentCallback<RewardedAd>? fullScreenContentCallback;

  int showCalls = 0;
  int disposeCalls = 0;

  @override
  Future<void> show({
    required OnUserEarnedRewardCallback onUserEarnedReward,
  }) async {
    showCalls++;
    if (onShow != null) {
      await onShow!(this, onUserEarnedReward);
    }
  }

  @override
  Future<void> dispose() async {
    disposeCalls++;
  }
}

void main() {
  group('AdMobRewardedAdService', () {
    test('blocks load and show without coordinator readiness', () async {
      int loaderCalls = 0;
      final coordinator = AdMobFamiliesConfigCoordinator(
        platformCheck: () => true,
        configUpdater: (_) async {},
        sdkInitializer: () async {},
      );

      final service = AdMobRewardedAdService(
        configCoordinator: coordinator,
        platformCheck: () => true,
        adUnitIdResolver: () => AdMobConfig.testRewardedAdUnitId,
        adLoader: ({
          required String adUnitId,
          required AdRequest request,
          required RewardedAdLoadCallback rewardedAdLoadCallback,
        }) async {
          loaderCalls++;
        },
      );
      addTearDown(service.dispose);

      await service.loadRewardedAd();
      expect(loaderCalls, 0);
      expect(service.state, RewardedAdState.failed);

      String? failedReason;
      final bool shown = await service.showRewardedAd(
        onUserEarnedReward: (_, _) {},
        onAdFailedToShow: (String reason) => failedReason = reason,
      );

      expect(shown, isFalse);
      expect(failedReason, isNotNull);
      expect(loaderCalls, 0);
    });

    test('passes NPA AdRequest for child/teen and standard AdRequest for older',
        () async {
      for (final (String category, bool? expectedNpa)
          in <(String, bool?)>[
        (AgeGateRepository.categoryChild, true),
        (AgeGateRepository.categoryTeen, true),
        (AgeGateRepository.categoryOlder, null),
      ]) {
        AdRequest? capturedRequest;
        String? capturedUnitId;

        final coordinator = AdMobFamiliesConfigCoordinator(
          platformCheck: () => true,
          configUpdater: (_) async {},
          sdkInitializer: () async {},
        );
        await coordinator.applyConfiguration(ageCategory: category);
        await coordinator.initializeMobileAds();

        final service = AdMobRewardedAdService(
          configCoordinator: coordinator,
          platformCheck: () => true,
          adUnitIdResolver: () => AdMobConfig.testRewardedAdUnitId,
          adLoader: ({
            required String adUnitId,
            required AdRequest request,
            required RewardedAdLoadCallback rewardedAdLoadCallback,
          }) async {
            capturedUnitId = adUnitId;
            capturedRequest = request;
            rewardedAdLoadCallback.onAdLoaded(_FakeRewardedAd());
          },
        );

        await service.loadRewardedAd();

        expect(capturedUnitId, AdMobConfig.testRewardedAdUnitId);
        expect(capturedRequest?.nonPersonalizedAds, expectedNpa);
        expect(service.isAdLoaded, isTrue);

        service.dispose();
      }
    });

    test('invalidates and disposes stale cached ad when configGeneration changes',
        () async {
      final coordinator = AdMobFamiliesConfigCoordinator(
        platformCheck: () => true,
        configUpdater: (_) async {},
        sdkInitializer: () async {},
      );
      await coordinator.applyConfiguration(
        ageCategory: AgeGateRepository.categoryChild,
      );
      await coordinator.initializeMobileAds();

      final _FakeRewardedAd loadedAd = _FakeRewardedAd();
      int loaderCalls = 0;

      final service = AdMobRewardedAdService(
        configCoordinator: coordinator,
        platformCheck: () => true,
        adUnitIdResolver: () => AdMobConfig.testRewardedAdUnitId,
        adLoader: ({
          required String adUnitId,
          required AdRequest request,
          required RewardedAdLoadCallback rewardedAdLoadCallback,
        }) async {
          loaderCalls++;
          if (loaderCalls == 1) {
            rewardedAdLoadCallback.onAdLoaded(loadedAd);
          }
        },
      );
      addTearDown(service.dispose);

      await service.loadRewardedAd();
      expect(service.isAdLoaded, isTrue);

      // Configuration changes (e.g. age re-applied) -> generation increments
      await coordinator.applyConfiguration(
        ageCategory: AgeGateRepository.categoryOlder,
      );

      expect(service.isAdLoaded, isFalse);

      String? failMessage;
      final bool shown = await service.showRewardedAd(
        onUserEarnedReward: (_, _) {},
        onAdFailedToShow: (String msg) => failMessage = msg,
      );

      expect(shown, isFalse);
      expect(failMessage, isNotNull);
      expect(loadedAd.showCalls, 0);
      expect(loadedAd.disposeCalls, 1);
    });

    test('prevents concurrent show calls, dispatches reward at most once, and dispatches dismissal callback',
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

      late _FakeRewardedAd activeAd;
      int rewardCount = 0;
      int dismissCount = 0;
      int failCount = 0;

      late AdMobRewardedAdService service;
      bool concurrentShowResult = true;

      activeAd = _FakeRewardedAd(
        onShow: (ad, onUserEarnedReward) async {
          // Attempt concurrent show while already showing
          concurrentShowResult = await service.showRewardedAd(
            onUserEarnedReward: (_, _) => rewardCount++,
          );
          // Simulate SDK firing reward callback twice
          onUserEarnedReward(ad, RewardItem(1, 'energy'));
          onUserEarnedReward(ad, RewardItem(1, 'energy'));
        },
      );

      int loadCount = 0;
      service = AdMobRewardedAdService(
        configCoordinator: coordinator,
        platformCheck: () => true,
        adUnitIdResolver: () => AdMobConfig.testRewardedAdUnitId,
        adLoader: ({
          required String adUnitId,
          required AdRequest request,
          required RewardedAdLoadCallback rewardedAdLoadCallback,
        }) async {
          loadCount++;
          if (loadCount == 1) {
            rewardedAdLoadCallback.onAdLoaded(activeAd);
          }
        },
      );
      addTearDown(service.dispose);

      await service.loadRewardedAd();
      expect(service.isAdLoaded, isTrue);

      final bool shown = await service.showRewardedAd(
        onUserEarnedReward: (_, _) => rewardCount++,
        onAdDismissed: () => dismissCount++,
        onAdFailedToShow: (_) => failCount++,
      );

      expect(shown, isTrue);
      expect(concurrentShowResult, isFalse);
      expect(activeAd.showCalls, 1);
      expect(rewardCount, 1);
      expect(dismissCount, 0);

      // Now simulate user dismissing the full-screen ad
      activeAd.fullScreenContentCallback?.onAdDismissedFullScreenContent
          ?.call(activeAd);
      // Duplicate dismiss must be ignored
      activeAd.fullScreenContentCallback?.onAdDismissedFullScreenContent
          ?.call(activeAd);

      expect(dismissCount, 1);
      expect(failCount, 0);
      expect(activeAd.disposeCalls, 1);
    });

    test('bounded retries stop after maxRetries without infinite loop',
        () async {
      final coordinator = AdMobFamiliesConfigCoordinator(
        platformCheck: () => true,
        configUpdater: (_) async {},
        sdkInitializer: () async {},
      );
      await coordinator.applyConfiguration(
        ageCategory: AgeGateRepository.categoryChild,
      );
      await coordinator.initializeMobileAds();

      int loadAttempts = 0;
      final service = AdMobRewardedAdService(
        configCoordinator: coordinator,
        platformCheck: () => true,
        maxRetries: 2,
        retryDelayBuilder: (_) => const Duration(milliseconds: 10),
        adUnitIdResolver: () => AdMobConfig.testRewardedAdUnitId,
        adLoader: ({
          required String adUnitId,
          required AdRequest request,
          required RewardedAdLoadCallback rewardedAdLoadCallback,
        }) async {
          loadAttempts++;
          rewardedAdLoadCallback.onAdFailedToLoad(
            LoadAdError(1, 'test', 'No fill', null),
          );
        },
      );
      addTearDown(service.dispose);

      await service.loadRewardedAd();
      await Future<void>.delayed(const Duration(milliseconds: 120));

      // Initial attempt + 2 retries = 3 total attempts (bounded)
      expect(loadAttempts, 3);
      expect(service.state, RewardedAdState.failed);
    });

    test('fails safely without crashing when AdMobConfig throws StateError',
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

      final service = AdMobRewardedAdService(
        configCoordinator: coordinator,
        platformCheck: () => true,
        adUnitIdResolver: () => AdMobConfig.resolveRewardedAdUnitId(
          isReleaseMode: true,
          isProductionEnv: true,
          prodUnitIdOverride: AdMobConfig.unconfiguredRewardedUnitPlaceholder,
        ),
      );
      addTearDown(service.dispose);

      await service.loadRewardedAd();
      expect(service.state, RewardedAdState.failed);
      expect(service.isAdLoaded, isFalse);
    });

    test('waits for in-flight background initialization and does not call RewardedAd.load before readiness',
        () async {
      final Completer<void> initCompleter = Completer<void>();
      int initCalls = 0;
      int adLoadCalls = 0;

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
      // Simulate main.dart non-blocking background initialization
      unawaited(coordinator.initializeMobileAds());

      final service = AdMobRewardedAdService(
        configCoordinator: coordinator,
        platformCheck: () => true,
        adUnitIdResolver: () => AdMobConfig.testRewardedAdUnitId,
        adLoader: ({
          required String adUnitId,
          required AdRequest request,
          required RewardedAdLoadCallback rewardedAdLoadCallback,
        }) async {
          adLoadCalls++;
          expect(coordinator.isReadyForAds, isTrue);
          expect(request.nonPersonalizedAds, isTrue);
          rewardedAdLoadCallback.onAdLoaded(_FakeRewardedAd());
        },
      );
      addTearDown(service.dispose);

      // Start ad load while SDK init is still in flight
      final Future<void> loadFuture = service.loadRewardedAd();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // RewardedAd.load MUST NOT have been called yet, and no duplicate init occurred
      expect(adLoadCalls, 0);
      expect(initCalls, 1);

      // Complete background SDK init -> ad load proceeds strictly afterward
      initCompleter.complete();
      await loadFuture;

      expect(adLoadCalls, 1);
      expect(initCalls, 1);
      expect(service.isAdLoaded, isTrue);
    });
  });
}
