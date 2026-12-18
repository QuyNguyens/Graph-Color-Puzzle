import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../age_gate/application/age_gate_providers.dart';
import '../data/services/admob_rewarded_ad_service.dart';
import '../domain/services/rewarded_ad_service.dart';

export '../domain/services/admob_config.dart';
export '../domain/services/rewarded_ad_service.dart';

/// Provider cung cấp Singleton RewardedAdService cho toàn ứng dụng.
///
/// Chỉ preload quảng cáo khi [AdMobFamiliesConfigCoordinator] đã xác nhận
/// độ tuổi hợp lệ, áp dụng RequestConfiguration và khởi tạo SDK thành công.
final rewardedAdServiceProvider = Provider<RewardedAdService>((ref) {
  final coordinator = ref.watch(adMobFamiliesCoordinatorProvider);
  final service = AdMobRewardedAdService(configCoordinator: coordinator);
  if (coordinator.isReadyForAds) {
    unawaited(service.loadRewardedAd());
  }
  ref.onDispose(() => service.dispose());
  return service;
});

/// StreamProvider theo dõi trạng thái tải/hiển thị của Rewarded Ad.
final rewardedAdStateProvider = StreamProvider<RewardedAdState>((ref) {
  final service = ref.watch(rewardedAdServiceProvider);
  return service.stateStream;
});
