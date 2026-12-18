import 'dart:async';

/// Trạng thái của Rewarded Ad
enum RewardedAdState {
  initial,
  loading,
  loaded,
  showing,
  failed,
}

/// Interface dịch vụ Rewarded Ads tuân thủ Clean Architecture.
/// Định nghĩa hợp đồng hiển thị quảng cáo trả thưởng và xử lý callback an toàn.
abstract class RewardedAdService {
  /// Chuẩn bị preload nếu cấu hình AdMob Families đã sẵn sàng.
  /// Không tự ý gọi `MobileAds.instance.initialize()` trước khi xác minh độ tuổi.
  Future<void> initialize();

  /// Nạp trước (preload) video quảng cáo trả thưởng sau khi coordinator xác nhận sẵn sàng.
  Future<void> loadRewardedAd();

  /// Hủy quảng cáo cache hiện tại và nạp lại theo `RequestConfiguration` mới nhất.
  void reloadAd();

  /// Hủy quảng cáo cache hiện tại và giữ trạng thái fail-closed khi cấu hình chưa sẵn sàng.
  void clearUnconfiguredAd();

  /// Kiểm tra quảng cáo đã sẵn sàng hiển thị hay chưa.
  bool get isAdLoaded;

  /// Trạng thái hiện tại của Ad.
  RewardedAdState get state;

  /// Stream thông báo khi trạng thái quảng cáo thay đổi.
  Stream<RewardedAdState> get stateStream;

  /// Hiển thị quảng cáo trả thưởng.
  /// - [onUserEarnedReward]: Callback kích hoạt TỐI ĐA một lần khi người chơi xem hết video và được AdMob xác nhận thưởng.
  /// - [onAdFailedToShow]: Callback khi việc hiển thị thất bại (chưa cấu hình, chưa tải xong, lỗi SDK...).
  /// - [onAdDismissed]: Callback khi người chơi đóng quảng cáo đã hiển thị (loại trừ lẫn nhau với [onAdFailedToShow]).
  Future<bool> showRewardedAd({
    required void Function(int amount, String type) onUserEarnedReward,
    void Function(String error)? onAdFailedToShow,
    void Function()? onAdDismissed,
  });

  /// Hủy tài nguyên khi cần.
  void dispose();
}
