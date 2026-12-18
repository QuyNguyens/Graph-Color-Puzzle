import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../l10n/app_localizations.dart';

/// Header hiển thị thông tin màn chơi, bộ đếm lỗi và nút thao tác nhanh.
/// Thiết kế hòa quyện với phong cách Midnight Slate / Deep Navy của màn chơi.
class GameHeader extends StatelessWidget implements PreferredSizeWidget {
  const GameHeader({
    super.key,
    required this.title,
    required this.remainingMistakes,
    required this.onRestartPressed,
    this.onBackPressed,
    this.isColoredLinesOn = true,
    this.remainingLinesQuota = 5,
    this.onToggleColoredLines,
  });

  final String title;
  final int remainingMistakes;
  final VoidCallback onRestartPressed;
  final VoidCallback? onBackPressed;
  final bool isColoredLinesOn;
  final int remainingLinesQuota;
  final VoidCallback? onToggleColoredLines;

  @override
  Size get preferredSize => const Size.fromHeight(88);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final canPop = Navigator.of(context).canPop();
    final showBackButton = onBackPressed != null || canPop;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Material(
        color: const Color(0xFF0F172A), // Slate 900
        child: SafeArea(
          bottom: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Row 1: Điều hướng và các nút thao tác gameplay
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 8, 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    if (showBackButton)
                      IconButton(
                        tooltip: l10n.backTooltip,
                        style: const ButtonStyle(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        constraints: const BoxConstraints(
                          minWidth: 40,
                          minHeight: 40,
                        ),
                        padding: const EdgeInsets.all(8),
                        icon: const Icon(
                          Icons.arrow_back_ios_new_rounded,
                          color: Colors.white70,
                          size: 20,
                        ),
                        onPressed:
                            onBackPressed ?? () => Navigator.of(context).pop(),
                      ),
                    Expanded(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          // Huy hiệu hiển thị số lượt lỗi còn lại (co gọn an toàn trên màn hẹp)
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerRight,
                              child: _buildMistakesBadge(context, l10n),
                            ),
                          ),
                          const SizedBox(width: 4),

                          // Nút bật/tắt đường nối màu (Colored Lines Toggle)
                          if (onToggleColoredLines != null)
                            Badge(
                              label: Text(
                                '$remainingLinesQuota',
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              backgroundColor: isColoredLinesOn
                                  ? const Color(0xFF0284C7)
                                  : const Color(0xFF475569),
                              textColor: Colors.white,
                              offset: const Offset(-2, 2),
                              child: IconButton(
                                tooltip: isColoredLinesOn
                                    ? '${l10n.coloredLinesOnTooltip} ($remainingLinesQuota/5)'
                                    : '${l10n.coloredLinesOffTooltip} ($remainingLinesQuota/5)',
                                style: const ButtonStyle(
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                constraints: const BoxConstraints(
                                  minWidth: 40,
                                  minHeight: 40,
                                ),
                                padding: const EdgeInsets.all(6),
                                visualDensity: VisualDensity.compact,
                                icon: Icon(
                                  isColoredLinesOn
                                      ? Icons.polyline_rounded
                                      : Icons.polyline_outlined,
                                  color: isColoredLinesOn
                                      ? const Color(0xFF38BDF8)
                                      : Colors.white38,
                                  size: 20,
                                ),
                                onPressed: onToggleColoredLines,
                              ),
                            ),

                          // Nút chơi lại kèm xác nhận
                          IconButton(
                            tooltip: l10n.restartFreeTooltip,
                            style: const ButtonStyle(
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            constraints: const BoxConstraints(
                              minWidth: 40,
                              minHeight: 40,
                            ),
                            padding: const EdgeInsets.all(6),
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(
                              Icons.refresh_rounded,
                              color: Colors.white70,
                              size: 22,
                            ),
                            onPressed: onRestartPressed,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Row 2: Tiêu đề đầy đủ của màn chơi (chiếm toàn bộ chiều ngang, tự động xuống dòng)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  title,
                  softWrap: true,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    height: 1.22,
                    color: Colors.white,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMistakesBadge(BuildContext context, AppLocalizations l10n) {
    Color badgeColor;
    Color textColor;
    IconData badgeIcon;

    if (remainingMistakes >= 2) {
      badgeColor = const Color(0xFF064E3B).withValues(alpha: 0.65); // Dark Emerald
      textColor = const Color(0xFF4ADE80); // Emerald 400
      badgeIcon = Icons.shield_outlined;
    } else if (remainingMistakes == 1) {
      badgeColor = const Color(0xFF78350F).withValues(alpha: 0.65); // Dark Amber
      textColor = const Color(0xFFFBBF24); // Amber 400
      badgeIcon = Icons.warning_amber_rounded;
    } else {
      badgeColor = const Color(0xFF7F1D1D).withValues(alpha: 0.65); // Dark Red
      textColor = const Color(0xFFF87171); // Red 400
      badgeIcon = Icons.error_outline_rounded;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: badgeColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: textColor.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(badgeIcon, size: 16, color: textColor),
          const SizedBox(width: 5),
          Text(
            l10n.mistakesBadge(remainingMistakes),
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.bold,
              color: textColor,
            ),
          ),
        ],
      ),
    );
  }
}
