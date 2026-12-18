import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'features/ads/application/admob_families_config_coordinator.dart';
import 'features/age_gate/data/repositories/age_gate_repository.dart';

/// Reads persisted age verification and prepares Families-compliant AdMob
/// configuration before launching the widget tree.
///
/// Startup sequence:
/// 1. Read verified age category from persistent storage.
/// 2. If missing/invalid/corrupt or unreadable: perform ZERO MobileAds calls.
/// 3. If valid: await [AdMobFamiliesConfigCoordinator.applyConfiguration] so
///    [RequestConfiguration] is guaranteed applied before SDK initialization.
/// 4. If configuration succeeds: trigger [AdMobFamiliesConfigCoordinator.initializeMobileAds]
///    asynchronously (`unawaited`) so slow native SDK startup never blocks `runApp()`.
///    Ad services strictly await readiness via `ensureReadyForAdRequest()`.
Future<void> bootstrapAgeAndAdMob({
  AgeGateRepository? ageGateRepository,
  AdMobFamiliesConfigCoordinator? coordinator,
}) async {
  String? storedAgeCategory;
  try {
    final AgeGateRepository repo = ageGateRepository ?? AgeGateRepository();
    storedAgeCategory = await repo.getVerifiedAgeCategory();
  } catch (e) {
    debugPrint('[AgeGate] Startup read failed; deferring AdMob init: $e');
    storedAgeCategory = null;
  }

  if (AgeGateRepository.isValidCategory(storedAgeCategory)) {
    final AdMobFamiliesConfigCoordinator activeCoordinator =
        coordinator ?? AdMobFamiliesConfigCoordinator.instance;
    final AdMobConfigResult configResult = await activeCoordinator
        .applyConfiguration(ageCategory: storedAgeCategory);
    if (configResult.success) {
      unawaited(activeCoordinator.initializeMobileAds());
    } else {
      debugPrint(
        '[AdMob] Deferring SDK initialization until Families configuration succeeds: '
        '${configResult.errorMessage}',
      );
    }
  } else {
    debugPrint(
      '[AdMob] Deferring SDK initialization until Age Gate verification completes.',
    );
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await bootstrapAgeAndAdMob();

  runApp(
    const ProviderScope(
      child: GraphColoringApp(),
    ),
  );
}
