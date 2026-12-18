import 'package:flutter_test/flutter_test.dart';
import 'package:graph_coloring/features/ads/domain/services/admob_config.dart';

void main() {
  group('AdMobConfig', () {
    test('exposes actual Graph Color Puzzle Android App ID', () {
      expect(
        AdMobConfig.prodAndroidAppId,
        'ca-app-pub-6862764122449806~6841706408',
      );
      expect(
        AdMobConfig.resolveAndroidAppId(
          isReleaseMode: true,
          isProductionEnv: true,
        ),
        'ca-app-pub-6862764122449806~6841706408',
      );
    });

    test('exposes official Graph Color Puzzle Production Rewarded Ad Unit ID',
        () {
      expect(
        AdMobConfig.prodRewardedAdUnitId,
        'ca-app-pub-6862764122449806/5506901440',
      );
      expect(
        AdMobConfig.isUnconfiguredPlaceholder(AdMobConfig.prodRewardedAdUnitId),
        isFalse,
      );
      expect(
        AdMobConfig.isGoogleSampleId(AdMobConfig.prodRewardedAdUnitId),
        isFalse,
      );
      expect(
        AdMobConfig.isValidAdMobAdUnitId(AdMobConfig.prodRewardedAdUnitId),
        isTrue,
      );
      expect(
        AdMobConfig.resolveRewardedAdUnitId(
          isReleaseMode: true,
          isProductionEnv: true,
        ),
        'ca-app-pub-6862764122449806/5506901440',
      );
    });

    test('preserves Google sample Rewarded Ad Unit ID in debug/testing', () {
      expect(
        AdMobConfig.testRewardedAdUnitId,
        'ca-app-pub-3940256099942544/5224354917',
      );
      expect(
        AdMobConfig.resolveRewardedAdUnitId(
          isReleaseMode: false,
          isProductionEnv: false,
        ),
        'ca-app-pub-3940256099942544/5224354917',
      );
    });

    test('rejects Google sample App ID and Rewarded Unit ID in production mode',
        () {
      expect(
        () => AdMobConfig.resolveAndroidAppId(
          isReleaseMode: true,
          isProductionEnv: true,
          envAppIdOverride: AdMobConfig.testAndroidAppId,
        ),
        throwsStateError,
      );

      expect(
        () => AdMobConfig.resolveRewardedAdUnitId(
          isReleaseMode: true,
          isProductionEnv: true,
          envUnitIdOverride: AdMobConfig.testRewardedAdUnitId,
        ),
        throwsStateError,
      );

      expect(
        () => AdMobConfig.resolveRewardedAdUnitId(
          isReleaseMode: false,
          isProductionEnv: true,
          prodUnitIdOverride: AdMobConfig.testRewardedAdUnitId,
        ),
        throwsStateError,
      );
    });

    test('fails safely in release build without ADMOB_ENV_PRODUCTION=true', () {
      expect(
        () => AdMobConfig.resolveAndroidAppId(
          isReleaseMode: true,
          isProductionEnv: false,
        ),
        throwsStateError,
      );
      expect(
        () => AdMobConfig.resolveRewardedAdUnitId(
          isReleaseMode: true,
          isProductionEnv: false,
        ),
        throwsStateError,
      );
    });

    test(
        'fails safely in production mode when production Rewarded Ad Unit ID is missing, placeholder, or malformed',
        () {
      expect(
        () => AdMobConfig.resolveRewardedAdUnitId(
          isReleaseMode: true,
          isProductionEnv: true,
          prodUnitIdOverride: AdMobConfig.unconfiguredRewardedUnitPlaceholder,
        ),
        throwsStateError,
      );
      expect(
        () => AdMobConfig.resolveRewardedAdUnitId(
          isReleaseMode: true,
          isProductionEnv: true,
          prodUnitIdOverride: '',
        ),
        throwsStateError,
      );
      expect(
        () => AdMobConfig.resolveRewardedAdUnitId(
          isReleaseMode: true,
          isProductionEnv: true,
          // App ID separator (~) instead of Ad Unit ID separator (/)
          prodUnitIdOverride: AdMobConfig.prodAndroidAppId,
        ),
        throwsStateError,
      );
      expect(
        () => AdMobConfig.resolveRewardedAdUnitId(
          isReleaseMode: true,
          isProductionEnv: true,
          envUnitIdOverride: 'not-a-valid-ad-unit-id',
        ),
        throwsStateError,
      );
      expect(
        () => AdMobConfig.resolveAndroidAppId(
          isReleaseMode: true,
          isProductionEnv: true,
          // Ad Unit ID separator (/) instead of App ID separator (~)
          envAppIdOverride: AdMobConfig.prodRewardedAdUnitId,
        ),
        throwsStateError,
      );
    });

    test('supports overriding production Rewarded Ad Unit ID via env parameter',
        () {
      const String suppliedProdId = 'ca-app-pub-6862764122449806/5506901440';
      expect(
        AdMobConfig.resolveRewardedAdUnitId(
          isReleaseMode: true,
          isProductionEnv: true,
          envUnitIdOverride: suppliedProdId,
        ),
        suppliedProdId,
      );
    });
  });
}
