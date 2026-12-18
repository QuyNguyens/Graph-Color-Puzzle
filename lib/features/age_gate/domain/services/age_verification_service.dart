import 'package:flutter/foundation.dart';

import '../../data/repositories/age_gate_repository.dart';

/// Validation errors returned when evaluating user-entered date of birth fields.
enum DateOfBirthValidationError {
  /// One or more of day, month, or year fields are empty.
  incomplete,

  /// One or more fields contain non-numeric characters or an invalid digit count
  /// (for example, a two-digit year or non-digit characters).
  invalidFormat,

  /// The entered day, month, and year do not form a valid Gregorian calendar date
  /// or fall before [AgeVerificationService.minValidYear].
  invalidDate,

  /// The entered date is in the future relative to the current local calendar date.
  futureDate,
}

/// Result of validating a user-entered Date of Birth and deriving an internal
/// age category.
///
/// Intentionally omits the raw date of birth so DOB values exist only temporarily
/// in memory during evaluation and are never persisted, logged, or transmitted.
@immutable
class DateOfBirthEvaluationResult {
  const DateOfBirthEvaluationResult._({
    required this.isValid,
    this.ageCategory,
    this.calculatedAge,
    this.error,
  });

  const DateOfBirthEvaluationResult.valid({
    required String ageCategory,
    required int calculatedAge,
  }) : this._(
          isValid: true,
          ageCategory: ageCategory,
          calculatedAge: calculatedAge,
        );

  const DateOfBirthEvaluationResult.invalid(
    DateOfBirthValidationError error,
  ) : this._(
          isValid: false,
          error: error,
        );

  /// Whether the input formed a valid, non-future calendar date.
  final bool isValid;

  /// Derived internal age category (`'child'`, `'teen'`, or `'older'`) when valid.
  final String? ageCategory;

  /// Exact completed years of age when valid.
  final int? calculatedAge;

  /// Neutral validation error when invalid.
  final DateOfBirthValidationError? error;
}

/// Pure calendar validator and exact age classifier for neutral DOB age screening.
///
/// Age boundaries (aligned with Google Play Families screening):
/// - `0–12` years -> `'child'`
/// - `13–17` years -> `'teen'`
/// - `18+` years -> `'older'`
/// - Invalid / future / missing -> rejected (never classified as `'older'`).
class AgeVerificationService {
  const AgeVerificationService._();

  /// Earliest accepted calendar birth year to reject impossible/malformed years.
  static const int minValidYear = 1900;

  static final RegExp _digitsOnlyPattern = RegExp(r'^\d+$');

  /// Returns `true` if [year] is a Gregorian leap year.
  static bool isLeapYear(int year) {
    return (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0);
  }

  /// Returns the exact number of days in [month] of [year], or `0` if invalid.
  static int daysInMonth(int year, int month) {
    switch (month) {
      case 1:
      case 3:
      case 5:
      case 7:
      case 8:
      case 10:
      case 12:
        return 31;
      case 4:
      case 6:
      case 9:
      case 11:
        return 30;
      case 2:
        return isLeapYear(year) ? 29 : 28;
      default:
        return 0;
    }
  }

  /// Validates raw Day, Month, and Year strings and calculates the exact age
  /// category against the local calendar date of [referenceDate] (defaults to
  /// `DateTime.now()`).
  static DateOfBirthEvaluationResult evaluateRawInputs({
    required String dayText,
    required String monthText,
    required String yearText,
    DateTime? referenceDate,
  }) {
    final String trimmedDay = dayText.trim();
    final String trimmedMonth = monthText.trim();
    final String trimmedYear = yearText.trim();

    if (trimmedDay.isEmpty || trimmedMonth.isEmpty || trimmedYear.isEmpty) {
      return const DateOfBirthEvaluationResult.invalid(
        DateOfBirthValidationError.incomplete,
      );
    }

    if (!_digitsOnlyPattern.hasMatch(trimmedDay) ||
        !_digitsOnlyPattern.hasMatch(trimmedMonth) ||
        !_digitsOnlyPattern.hasMatch(trimmedYear) ||
        trimmedDay.length > 2 ||
        trimmedMonth.length > 2 ||
        trimmedYear.length != 4) {
      return const DateOfBirthEvaluationResult.invalid(
        DateOfBirthValidationError.invalidFormat,
      );
    }

    final int? day = int.tryParse(trimmedDay);
    final int? month = int.tryParse(trimmedMonth);
    final int? year = int.tryParse(trimmedYear);

    if (day == null || month == null || year == null) {
      return const DateOfBirthEvaluationResult.invalid(
        DateOfBirthValidationError.invalidFormat,
      );
    }

    return evaluateDate(
      day: day,
      month: month,
      year: year,
      referenceDate: referenceDate,
    );
  }

  /// Validates numeric [day], [month], [year] values and computes exact age
  /// using full local calendar day/month/year comparison against today.
  static DateOfBirthEvaluationResult evaluateDate({
    required int day,
    required int month,
    required int year,
    DateTime? referenceDate,
  }) {
    if (year < minValidYear || month < 1 || month > 12) {
      return const DateOfBirthEvaluationResult.invalid(
        DateOfBirthValidationError.invalidDate,
      );
    }

    final int maxDay = daysInMonth(year, month);
    if (day < 1 || day > maxDay) {
      return const DateOfBirthEvaluationResult.invalid(
        DateOfBirthValidationError.invalidDate,
      );
    }

    final DateTime dob = DateTime(year, month, day);
    if (dob.year != year || dob.month != month || dob.day != day) {
      return const DateOfBirthEvaluationResult.invalid(
        DateOfBirthValidationError.invalidDate,
      );
    }

    final DateTime now = (referenceDate ?? DateTime.now()).toLocal();
    final DateTime today = DateTime(now.year, now.month, now.day);

    if (dob.isAfter(today)) {
      return const DateOfBirthEvaluationResult.invalid(
        DateOfBirthValidationError.futureDate,
      );
    }

    int age = today.year - dob.year;
    final bool hasHadBirthdayThisYear = today.month > dob.month ||
        (today.month == dob.month && today.day >= dob.day);
    if (!hasHadBirthdayThisYear) {
      age -= 1;
    }

    if (age < 0) {
      return const DateOfBirthEvaluationResult.invalid(
        DateOfBirthValidationError.futureDate,
      );
    }

    final String category = classifyAge(age);
    return DateOfBirthEvaluationResult.valid(
      ageCategory: category,
      calculatedAge: age,
    );
  }

  /// Maps exact completed years of age to the internal age category.
  ///
  /// - `0–12` -> `'child'`
  /// - `13–17` -> `'teen'`
  /// - `18+` -> `'older'`
  /// - Negative values fail closed to `'child'`.
  static String classifyAge(int ageYears) {
    if (ageYears < 13) {
      return AgeGateRepository.categoryChild;
    }
    if (ageYears < 18) {
      return AgeGateRepository.categoryTeen;
    }
    return AgeGateRepository.categoryOlder;
  }
}
