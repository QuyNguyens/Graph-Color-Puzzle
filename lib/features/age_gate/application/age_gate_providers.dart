import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ads/application/admob_families_config_coordinator.dart';
import '../data/repositories/age_gate_repository.dart';

export '../../ads/application/admob_families_config_coordinator.dart';
export '../data/repositories/age_gate_repository.dart';
export '../domain/services/age_verification_service.dart';

/// Provider supplying the singleton [AgeGateRepository].
final ageGateRepositoryProvider = Provider<AgeGateRepository>((ref) {
  return AgeGateRepository();
});

/// Provider supplying the process-wide [AdMobFamiliesConfigCoordinator].
final adMobFamiliesCoordinatorProvider =
    Provider<AdMobFamiliesConfigCoordinator>((ref) {
  return AdMobFamiliesConfigCoordinator.instance;
});
