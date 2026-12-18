import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../l10n/app_localizations.dart';
import '../../../../theme/app_theme.dart';
import '../../domain/services/age_verification_service.dart';

/// Neutral, objective Date of Birth (DOB) age-screening modal dialog for
/// Google Play Families Policy and AdMob compliance.
///
/// Guarantees:
/// 1. Presents three completely empty numeric fields (Day, Month, Year) with no
///    preset date, no default DOB, no direct age-category buttons, no Skip or
///    dismiss action, and neutral wording that never encourages entering an
///    older age or implies an 18+ requirement.
/// 2. Evaluates the calendar date (including Gregorian leap years and future
///    dates) strictly in memory and derives only the internal age category
///    (`'child'` 0–12, `'teen'` 13–17, `'older'` 18+). Raw DOB is never
///    persisted, logged, or transmitted.
/// 3. Non-dismissible until persistence succeeds; Android Back cannot bypass.
/// 4. Does not block children or teenagers from playing the full puzzle game.
/// 5. On validation or persistence failure, keeps the dialog locked and shows
///    a neutral inline error message.
class AgeGateDialog extends StatefulWidget {
  const AgeGateDialog({
    super.key,
    required this.onAgeSelected,
    @visibleForTesting this.referenceDate,
  });

  /// Asynchronous callback receiving ONLY the derived age category
  /// (`'child'`, `'teen'`, or `'older'`). Raw DOB is never passed or persisted.
  /// Must complete without throwing to dismiss the dialog.
  final Future<void> Function(String category) onAgeSelected;

  /// Optional reference date injected by tests for deterministic age evaluation.
  final DateTime? referenceDate;

  @override
  State<AgeGateDialog> createState() => _AgeGateDialogState();
}

class _AgeGateDialogState extends State<AgeGateDialog> {
  final TextEditingController _dayController = TextEditingController();
  final TextEditingController _monthController = TextEditingController();
  final TextEditingController _yearController = TextEditingController();

  final FocusNode _dayFocusNode = FocusNode();
  final FocusNode _monthFocusNode = FocusNode();
  final FocusNode _yearFocusNode = FocusNode();

  bool _isSaving = false;
  String? _errorMessage;

  @override
  void dispose() {
    _dayController.clear();
    _monthController.clear();
    _yearController.clear();
    _dayController.dispose();
    _monthController.dispose();
    _yearController.dispose();
    _dayFocusNode.dispose();
    _monthFocusNode.dispose();
    _yearFocusNode.dispose();
    super.dispose();
  }

  void _clearErrorOnEdit() {
    if (_errorMessage != null) {
      setState(() {
        _errorMessage = null;
      });
    }
  }

  String _localizeValidationError(
    AppLocalizations l10n,
    DateOfBirthValidationError error,
  ) {
    switch (error) {
      case DateOfBirthValidationError.incomplete:
        return l10n.ageGateErrorIncomplete;
      case DateOfBirthValidationError.invalidFormat:
        return l10n.ageGateErrorInvalidFormat;
      case DateOfBirthValidationError.invalidDate:
        return l10n.ageGateErrorInvalidDate;
      case DateOfBirthValidationError.futureDate:
        return l10n.ageGateErrorFutureDate;
    }
  }

  Future<void> _handleContinue() async {
    if (_isSaving) return;

    final AppLocalizations l10n = AppLocalizations.of(context);
    final DateOfBirthEvaluationResult evaluation =
        AgeVerificationService.evaluateRawInputs(
      dayText: _dayController.text,
      monthText: _monthController.text,
      yearText: _yearController.text,
      referenceDate: widget.referenceDate,
    );

    if (!evaluation.isValid || evaluation.ageCategory == null) {
      setState(() {
        _errorMessage = _localizeValidationError(
          l10n,
          evaluation.error ?? DateOfBirthValidationError.invalidDate,
        );
      });
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      await widget.onAgeSelected(evaluation.ageCategory!).timeout(
            const Duration(seconds: 6),
            onTimeout: () => throw TimeoutException('Age verification timed out'),
          );
      // Clear ephemeral DOB text immediately after persistence completes.
      _dayController.clear();
      _monthController.clear();
      _yearController.clear();
      if (mounted) {
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        } else {
          setState(() {
            _isSaving = false;
          });
        }
      }
    } catch (e) {
      debugPrint('[AgeGate] onAgeSelected error: $e');
      if (mounted) {
        setState(() {
          _isSaving = false;
          _errorMessage = AppLocalizations.of(context).ageGateSaveError;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, dynamic _) {
        // Neutral DOB verification is mandatory; system Back cannot bypass it.
      },
      child: Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 26),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: const BorderRadius.all(Radius.circular(24)),
              border: Border.all(
                color: AppColors.accent.withValues(alpha: 0.45),
                width: 1.5,
              ),
              boxShadow: const <BoxShadow>[
                BoxShadow(
                  color: Color(0x66000000),
                  blurRadius: 24,
                  offset: Offset(0, 10),
                ),
              ],
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.backgroundPrimary,
                      border: Border.all(
                        color: AppColors.accent.withValues(alpha: 0.7),
                        width: 2,
                      ),
                    ),
                    child: const Icon(
                      Icons.verified_user_outlined,
                      size: 34,
                      color: AppColors.accent,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    l10n.ageGateTitle,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.4,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    l10n.ageGateMessage,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFFCBD5E1),
                      fontSize: 13.5,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Three empty numeric DOB fields: Day, Month, Year (no preset)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        flex: 2,
                        child: _DobNumberField(
                          fieldKey: const ValueKey<String>('age_gate_day_field'),
                          label: l10n.ageGateDayLabel,
                          hint: l10n.ageGateDayHint,
                          controller: _dayController,
                          focusNode: _dayFocusNode,
                          maxLength: 2,
                          enabled: !_isSaving,
                          textInputAction: TextInputAction.next,
                          onChanged: (String value) {
                            _clearErrorOnEdit();
                            if (value.length == 2) {
                              _monthFocusNode.requestFocus();
                            }
                          },
                          onSubmitted: (_) => _monthFocusNode.requestFocus(),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: _DobNumberField(
                          fieldKey:
                              const ValueKey<String>('age_gate_month_field'),
                          label: l10n.ageGateMonthLabel,
                          hint: l10n.ageGateMonthHint,
                          controller: _monthController,
                          focusNode: _monthFocusNode,
                          maxLength: 2,
                          enabled: !_isSaving,
                          textInputAction: TextInputAction.next,
                          onChanged: (String value) {
                            _clearErrorOnEdit();
                            if (value.length == 2) {
                              _yearFocusNode.requestFocus();
                            }
                          },
                          onSubmitted: (_) => _yearFocusNode.requestFocus(),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 3,
                        child: _DobNumberField(
                          fieldKey:
                              const ValueKey<String>('age_gate_year_field'),
                          label: l10n.ageGateYearLabel,
                          hint: l10n.ageGateYearHint,
                          controller: _yearController,
                          focusNode: _yearFocusNode,
                          maxLength: 4,
                          enabled: !_isSaving,
                          textInputAction: TextInputAction.done,
                          onChanged: (_) => _clearErrorOnEdit(),
                          onSubmitted: (_) => _handleContinue(),
                        ),
                      ),
                    ],
                  ),

                  if (_errorMessage != null) ...<Widget>[
                    const SizedBox(height: 14),
                    Container(
                      key: const ValueKey<String>('age_gate_error_banner'),
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.errorSurface.withValues(alpha: 0.65),
                        borderRadius:
                            const BorderRadius.all(Radius.circular(12)),
                        border: Border.all(
                          color: AppColors.error.withValues(alpha: 0.55),
                          width: 1,
                        ),
                      ),
                      child: Row(
                        children: <Widget>[
                          const Icon(
                            Icons.error_outline_rounded,
                            size: 18,
                            color: Color(0xFFF87171),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _errorMessage!,
                              style: const TextStyle(
                                color: Color(0xFFFCA5A5),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                height: 1.35,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 20),

                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      key: const ValueKey<String>('age_gate_continue_button'),
                      onPressed: _isSaving ? null : _handleContinue,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.accent,
                        disabledBackgroundColor:
                            AppColors.accent.withValues(alpha: 0.4),
                        foregroundColor: AppColors.backgroundPrimary,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: const RoundedRectangleBorder(
                          borderRadius: BorderRadius.all(Radius.circular(14)),
                        ),
                      ),
                      child: _isSaving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: AppColors.backgroundPrimary,
                              ),
                            )
                          : Text(
                              l10n.ageGateContinue,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.3,
                              ),
                            ),
                    ),
                  ),

                  const SizedBox(height: 14),

                  Text(
                    l10n.ageGatePrivacyNotice,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 11.5,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DobNumberField extends StatelessWidget {
  const _DobNumberField({
    required this.fieldKey,
    required this.label,
    required this.hint,
    required this.controller,
    required this.focusNode,
    required this.maxLength,
    required this.enabled,
    required this.textInputAction,
    required this.onChanged,
    required this.onSubmitted,
  });

  final ValueKey<String> fieldKey;
  final String label;
  final String hint;
  final TextEditingController controller;
  final FocusNode focusNode;
  final int maxLength;
  final bool enabled;
  final TextInputAction textInputAction;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 6),
          child: Text(
            label,
            style: const TextStyle(
              color: Color(0xFFCBD5E1),
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.3,
            ),
          ),
        ),
        TextField(
          key: fieldKey,
          controller: controller,
          focusNode: focusNode,
          enabled: enabled,
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          textInputAction: textInputAction,
          maxLength: maxLength,
          inputFormatters: <TextInputFormatter>[
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(maxLength),
          ],
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w700,
            letterSpacing: 1,
          ),
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          decoration: InputDecoration(
            counterText: '',
            hintText: hint,
            hintStyle: TextStyle(
              color: Colors.white.withValues(alpha: 0.3),
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
            filled: true,
            fillColor: AppColors.backgroundPrimary,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 13,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: const BorderRadius.all(Radius.circular(14)),
              borderSide: BorderSide(
                color: AppColors.accent.withValues(alpha: 0.38),
                width: 1.4,
              ),
            ),
            focusedBorder: const OutlineInputBorder(
              borderRadius: BorderRadius.all(Radius.circular(14)),
              borderSide: BorderSide(
                color: AppColors.accent,
                width: 2,
              ),
            ),
            disabledBorder: OutlineInputBorder(
              borderRadius: const BorderRadius.all(Radius.circular(14)),
              borderSide: BorderSide(
                color: Colors.white.withValues(alpha: 0.14),
                width: 1.4,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
