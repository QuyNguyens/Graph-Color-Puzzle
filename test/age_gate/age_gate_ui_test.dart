import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:graph_coloring/app.dart';
import 'package:graph_coloring/features/ads/application/ad_providers.dart';
import 'package:graph_coloring/features/age_gate/application/age_gate_providers.dart';
import 'package:graph_coloring/features/age_gate/presentation/widgets/age_gate_dialog.dart';
import 'package:graph_coloring/features/campaign/presentation/screens/campaign_home_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestAgeGateStore implements AgeGateKeyValueStore {
  _TestAgeGateStore([Map<String, String>? initial])
      : data = Map<String, String>.from(initial ?? <String, String>{});

  final Map<String, String> data;
  bool throwOnRead = false;
  bool throwOnWrite = false;

  @override
  Future<bool> containsKey(String key) async {
    if (throwOnRead) throw Exception('Simulated storage read error');
    return data.containsKey(key);
  }

  @override
  Future<String?> getString(String key) async {
    if (throwOnRead) throw Exception('Simulated storage read error');
    return data[key];
  }

  @override
  Future<void> remove(String key) async {
    if (throwOnWrite) throw Exception('Simulated storage write error');
    data.remove(key);
  }

  @override
  Future<void> setString(String key, String value) async {
    if (throwOnWrite) throw Exception('Simulated storage write error');
    data[key] = value;
  }
}

class _NoOpRewardedAdService implements RewardedAdService {
  int reloadCalls = 0;
  int clearCalls = 0;

  @override
  void clearUnconfiguredAd() => clearCalls++;

  @override
  void dispose() {}

  @override
  Future<void> initialize() async {}

  @override
  bool get isAdLoaded => false;

  @override
  Future<void> loadRewardedAd() async {}

  @override
  void reloadAd() => reloadCalls++;

  @override
  Future<bool> showRewardedAd({
    required void Function(int amount, String type) onUserEarnedReward,
    void Function(String error)? onAdFailedToShow,
    void Function()? onAdDismissed,
  }) async {
    return false;
  }

  @override
  RewardedAdState get state => RewardedAdState.initial;

  @override
  Stream<RewardedAdState> get stateStream =>
      const Stream<RewardedAdState>.empty();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('AgeGate UI & Startup Flow', () {
    testWidgets(
        'fresh install shows neutral DOB AgeGateDialog (no preset/category buttons), blocks back button, validates invalid DOBs, and unlocks with child-safe config after teen DOB',
        (WidgetTester tester) async {
      final store = _TestAgeGateStore();
      final repo = AgeGateRepository(store: store);
      final adService = _NoOpRewardedAdService();
      final List<RequestConfiguration> configs = <RequestConfiguration>[];
      int initCalls = 0;

      final coordinator = AdMobFamiliesConfigCoordinator(
        platformCheck: () => true,
        configUpdater: (RequestConfiguration cfg) async => configs.add(cfg),
        sdkInitializer: () async => initCalls++,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ageGateRepositoryProvider.overrideWithValue(repo),
            adMobFamiliesCoordinatorProvider.overrideWithValue(coordinator),
            rewardedAdServiceProvider.overrideWithValue(adService),
          ],
          child: const GraphColoringApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Age Gate must be visible on fresh install with ZERO AdMob calls before DOB entry.
      expect(find.byType(AgeGateDialog), findsOneWidget);
      expect(configs, isEmpty);
      expect(initCalls, 0);

      // Three empty DOB fields and Continue button exist; NO direct age-category buttons.
      final Finder dayField =
          find.byKey(const ValueKey<String>('age_gate_day_field'));
      final Finder monthField =
          find.byKey(const ValueKey<String>('age_gate_month_field'));
      final Finder yearField =
          find.byKey(const ValueKey<String>('age_gate_year_field'));
      final Finder continueButton =
          find.byKey(const ValueKey<String>('age_gate_continue_button'));
      expect(dayField, findsOneWidget);
      expect(monthField, findsOneWidget);
      expect(yearField, findsOneWidget);
      expect(continueButton, findsOneWidget);
      expect(find.byKey(const ValueKey<String>('age_option_under_16')), findsNothing);
      expect(find.byKey(const ValueKey<String>('age_option_18_or_older')), findsNothing);

      // Verify fields start completely empty (no preset DOB).
      expect(tester.widget<TextField>(dayField).controller?.text, isEmpty);
      expect(tester.widget<TextField>(monthField).controller?.text, isEmpty);
      expect(tester.widget<TextField>(yearField).controller?.text, isEmpty);

      // System Back must NOT dismiss the Age Gate.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(AgeGateDialog), findsOneWidget);

      // Empty submit shows inline validation error and makes zero AdMob calls.
      await tester.tap(continueButton);
      await tester.pumpAndSettle();
      expect(find.byType(AgeGateDialog), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('age_gate_error_banner')),
        findsOneWidget,
      );
      expect(initCalls, 0);

      // Impossible date (31/02/2010) shows validation error and remains locked.
      await tester.enterText(dayField, '31');
      await tester.enterText(monthField, '02');
      await tester.enterText(yearField, '2010');
      await tester.tap(continueButton);
      await tester.pumpAndSettle();
      expect(find.byType(AgeGateDialog), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('age_gate_error_banner')),
        findsOneWidget,
      );
      expect(initCalls, 0);

      // Enter valid teen DOB (15 years old relative to current year) -> 'teen'
      final int teenYear = DateTime.now().year - 15;
      await tester.enterText(dayField, '01');
      await tester.enterText(monthField, '01');
      await tester.enterText(yearField, '$teenYear');
      await tester.tap(continueButton);
      await tester.pumpAndSettle();

      // Dialog dismisses, ONLY derived category + v3 version + timestamp persisted (never raw DOB).
      expect(find.byType(AgeGateDialog), findsNothing);
      expect(await repo.getVerifiedAgeCategory(), AgeGateRepository.categoryTeen);
      expect(store.data.keys.toSet(), <String>{
        AgeGateRepository.userAgeCategoryKey,
        AgeGateRepository.userAgeCategoryVersionKey,
        AgeGateRepository.userAgeCategoryVerifiedAtKey,
      });
      expect(store.data.values.any((String v) => v.contains('$teenYear')), isFalse);

      // CHILD treatment + G rating + NPA applied before SDK initialization.
      expect(configs, hasLength(1));
      expect(configs.single.ageRestrictedTreatment, AgeRestrictedTreatment.child);
      expect(configs.single.maxAdContentRating, MaxAdContentRating.g);
      expect(coordinator.buildAdRequest().nonPersonalizedAds, isTrue);
      expect(initCalls, 1);
      expect(adService.reloadCalls, 1);
    });

    testWidgets(
        'legacy v2 three-choice record is invalidated on launch, shows DOB gate without initializing AdMob, and preserves game progress',
        (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'campaign_progress_v1': '{"stars": 18}',
        'game_sound_enabled': false,
        AgeGateRepository.userAgeCategoryKey: AgeGateRepository.categoryOlder,
        AgeGateRepository.userAgeCategoryVersionKey: '2',
      });

      final repo = AgeGateRepository.fromLegacySharedPreferences();
      final adService = _NoOpRewardedAdService();
      int configCalls = 0;
      int initCalls = 0;

      final coordinator = AdMobFamiliesConfigCoordinator(
        platformCheck: () => true,
        configUpdater: (_) async => configCalls++,
        sdkInitializer: () async => initCalls++,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ageGateRepositoryProvider.overrideWithValue(repo),
            adMobFamiliesCoordinatorProvider.overrideWithValue(coordinator),
            rewardedAdServiceProvider.overrideWithValue(adService),
          ],
          child: const GraphColoringApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Legacy v2 adult selection must NOT be trusted; DOB gate must appear with 0 SDK calls.
      expect(find.byType(AgeGateDialog), findsOneWidget);
      expect(configCalls, 0);
      expect(initCalls, 0);

      // Unrelated game progress & settings must remain preserved.
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('campaign_progress_v1'), '{"stars": 18}');
      expect(prefs.getBool('game_sound_enabled'), isFalse);

      // Complete DOB verification as adult (25 years old)
      final int adultYear = DateTime.now().year - 25;
      await tester.enterText(
        find.byKey(const ValueKey<String>('age_gate_day_field')),
        '10',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('age_gate_month_field')),
        '03',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('age_gate_year_field')),
        '$adultYear',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('age_gate_continue_button')),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AgeGateDialog), findsNothing);
      expect(await repo.getVerifiedAgeCategory(), AgeGateRepository.categoryOlder);
      expect(configCalls, 1);
      expect(initCalls, 1);
      expect(
        coordinator.appliedTreatment,
        AgeRestrictedTreatment.unspecified,
      );
    });

    testWidgets('storage write failure keeps AgeGateDialog locked with error banner',
        (WidgetTester tester) async {
      final store = _TestAgeGateStore()..throwOnWrite = true;
      final repo = AgeGateRepository(store: store);
      final adService = _NoOpRewardedAdService();
      int initCalls = 0;

      final coordinator = AdMobFamiliesConfigCoordinator(
        platformCheck: () => true,
        configUpdater: (_) async {},
        sdkInitializer: () async => initCalls++,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ageGateRepositoryProvider.overrideWithValue(repo),
            adMobFamiliesCoordinatorProvider.overrideWithValue(coordinator),
            rewardedAdServiceProvider.overrideWithValue(adService),
          ],
          child: const GraphColoringApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AgeGateDialog), findsOneWidget);

      final int childYear = DateTime.now().year - 9;
      await tester.enterText(
        find.byKey(const ValueKey<String>('age_gate_day_field')),
        '12',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('age_gate_month_field')),
        '04',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('age_gate_year_field')),
        '$childYear',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('age_gate_continue_button')),
      );
      await tester.pumpAndSettle();

      // Must remain locked with localized error banner and zero SDK init.
      expect(find.byType(AgeGateDialog), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('age_gate_error_banner')),
        findsOneWidget,
      );
      expect(initCalls, 0);

      // Recover once storage write succeeds
      store.throwOnWrite = false;
      await tester.tap(
        find.byKey(const ValueKey<String>('age_gate_continue_button')),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AgeGateDialog), findsNothing);
      expect(await repo.getVerifiedAgeCategory(), AgeGateRepository.categoryChild);
      expect(initCalls, 1);
    });

    testWidgets('storage read failure shows retry dialog and blocks until resolved',
        (WidgetTester tester) async {
      final store = _TestAgeGateStore()..throwOnRead = true;
      final repo = AgeGateRepository(store: store);
      final adService = _NoOpRewardedAdService();
      final coordinator = AdMobFamiliesConfigCoordinator(
        platformCheck: () => true,
        configUpdater: (_) async {},
        sdkInitializer: () async {},
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ageGateRepositoryProvider.overrideWithValue(repo),
            adMobFamiliesCoordinatorProvider.overrideWithValue(coordinator),
            rewardedAdServiceProvider.overrideWithValue(adService),
          ],
          child: const GraphColoringApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('storage_error_retry_button')),
        findsOneWidget,
      );

      // Resolve read error and tap Retry -> Age Gate appears
      store.throwOnRead = false;
      await tester.tap(
        find.byKey(const ValueKey<String>('storage_error_retry_button')),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AgeGateDialog), findsOneWidget);
    });

    testWidgets('Reset Progress clears game data without erasing verified v3 age',
        (WidgetTester tester) async {
      const String verifiedAtIso = '2026-06-15T10:30:00.000Z';
      SharedPreferences.setMockInitialValues(<String, Object>{
        'game_sound_enabled': false,
        AgeGateRepository.userAgeCategoryKey: AgeGateRepository.categoryOlder,
        AgeGateRepository.userAgeCategoryVersionKey: '3',
        AgeGateRepository.userAgeCategoryVerifiedAtKey: verifiedAtIso,
      });

      final repo = AgeGateRepository.fromLegacySharedPreferences();
      final adService = _NoOpRewardedAdService();
      final coordinator = AdMobFamiliesConfigCoordinator(
        platformCheck: () => true,
        configUpdater: (_) async {},
        sdkInitializer: () async {},
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ageGateRepositoryProvider.overrideWithValue(repo),
            adMobFamiliesCoordinatorProvider.overrideWithValue(coordinator),
            rewardedAdServiceProvider.overrideWithValue(adService),
          ],
          child: const GraphColoringApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Already verified -> no Age Gate shown
      expect(find.byType(CampaignHomeScreen), findsOneWidget);
      expect(find.byType(AgeGateDialog), findsNothing);
      expect(coordinator.isReadyForAds, isTrue);

      // Open GameInfoDialog -> tap Reset Progress -> confirm Reset
      await tester.tap(find.byIcon(Icons.info_outline_rounded));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.restart_alt_rounded));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Reset'));
      await tester.pumpAndSettle();

      // Game prefs cleared, age verification preserved, Age Gate not re-triggered
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('game_sound_enabled'), isFalse);
      expect(
        await repo.getVerifiedAgeCategory(),
        AgeGateRepository.categoryOlder,
      );
      expect(find.byType(AgeGateDialog), findsNothing);
      expect(coordinator.isReadyForAds, isTrue);
    });
  });

  group('Android Manifest, Gradle & Auto Backup configuration', () {
    test('AndroidManifest.xml retains AD_ID, removes ACCESS_ADSERVICES_*, uses placeholder App ID and backup rules',
        () {
      final String manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

      expect(manifest, contains('xmlns:tools="http://schemas.android.com/tools"'));
      expect(
        manifest,
        contains('<uses-permission android:name="android.permission.INTERNET"/>'),
      );
      expect(
        manifest,
        contains(
          '<uses-permission android:name="android.permission.ACCESS_ADSERVICES_AD_ID" tools:node="remove"/>',
        ),
      );
      expect(
        manifest,
        contains(
          '<uses-permission android:name="android.permission.ACCESS_ADSERVICES_ATTRIBUTION" tools:node="remove"/>',
        ),
      );
      expect(
        manifest,
        contains(
          '<uses-permission android:name="android.permission.ACCESS_ADSERVICES_TOPICS" tools:node="remove"/>',
        ),
      );
      // AD_ID must NEVER be removed
      expect(
        manifest,
        isNot(contains('com.google.android.gms.permission.AD_ID" tools:node="remove"')),
      );
      expect(manifest, contains(r'android:value="${admobAppId}"'));
      expect(
        manifest,
        isNot(contains('ca-app-pub-3940256099942544~3347511713')),
      );
      expect(manifest, contains('android:fullBackupContent="@xml/backup_rules"'));
      expect(
        manifest,
        contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
      );
    });

    test('backup_rules.xml and data_extraction_rules.xml exclude DataStore age gate without excluding legacy game progress XML',
        () {
      final String backupRules =
          File('android/app/src/main/res/xml/backup_rules.xml').readAsStringSync();
      final String dataExtractionRules =
          File('android/app/src/main/res/xml/data_extraction_rules.xml')
              .readAsStringSync();

      expect(backupRules, contains('<exclude domain="file" path="datastore" />'));
      expect(
        backupRules,
        contains(
          '<exclude domain="file" path="datastore/FlutterSharedPreferences.preferences_pb" />',
        ),
      );
      expect(
        backupRules,
        isNot(contains('<exclude domain="sharedpref" path="FlutterSharedPreferences.xml"')),
      );

      expect(dataExtractionRules, contains('<cloud-backup>'));
      expect(dataExtractionRules, contains('<device-transfer>'));
      expect(
        dataExtractionRules,
        contains('<exclude domain="file" path="datastore" />'),
      );
      expect(
        dataExtractionRules,
        isNot(contains('<exclude domain="sharedpref" path="FlutterSharedPreferences.xml"')),
      );
    });

    test('Gradle injects actual Graph Color Puzzle AdMob App ID without altering package or version',
        () {
      final String gradleProps =
          File('android/gradle.properties').readAsStringSync();
      final String buildGradle =
          File('android/app/build.gradle.kts').readAsStringSync();

      expect(
        gradleProps,
        contains('app.admobAppId=ca-app-pub-6862764122449806~6841706408'),
      );
      expect(buildGradle, contains('manifestPlaceholders["admobAppId"]'));
      expect(buildGradle, contains('applicationId = "com.playmojo.graphcolorpuzzle"'));
      expect(buildGradle, contains('namespace = "com.playmojo.graph_coloring"'));
      expect(buildGradle, contains('proguard-rules.pro'));
    });
  });
}
