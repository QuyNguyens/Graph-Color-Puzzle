import 'package:flutter_test/flutter_test.dart';
import 'package:graph_coloring/features/age_gate/data/repositories/age_gate_repository.dart';
import 'package:graph_coloring/features/age_gate/domain/services/age_verification_service.dart';

void main() {
  final DateTime refDate = DateTime(2026, 6, 15);

  group('AgeVerificationService - DOB validation', () {
    test('rejects empty or whitespace-only fields', () {
      for (final (String d, String m, String y) in <(String, String, String)>[
        ('', '', ''),
        ('', '05', '2010'),
        ('15', '', '2010'),
        ('15', '05', ''),
        ('  ', '05', '2010'),
        ('15', '  ', '2010'),
        ('15', '05', '    '),
      ]) {
        final result = AgeVerificationService.evaluateRawInputs(
          dayText: d,
          monthText: m,
          yearText: y,
          referenceDate: refDate,
        );
        expect(result.isValid, isFalse);
        expect(result.error, DateOfBirthValidationError.incomplete);
        expect(result.ageCategory, isNull);
      }
    });

    test('rejects non-numeric input and malformed years (including 2-digit years)',
        () {
      for (final (String d, String m, String y) in <(String, String, String)>[
        ('ab', '05', '2010'),
        ('15', 'xx', '2010'),
        ('15', '05', '20ab'),
        ('-1', '05', '2010'),
        ('15', '05', '99'),
        ('15', '05', '999'),
        ('15', '05', '20010'),
        ('105', '05', '2010'),
        ('15', '005', '2010'),
      ]) {
        final result = AgeVerificationService.evaluateRawInputs(
          dayText: d,
          monthText: m,
          yearText: y,
          referenceDate: refDate,
        );
        expect(result.isValid, isFalse, reason: 'Failed for $d/$m/$y');
        expect(result.error, DateOfBirthValidationError.invalidFormat);
        expect(result.ageCategory, isNull);
      }
    });

    test('rejects impossible calendar dates such as 31/02, 31/04, 00/05, 15/13',
        () {
      for (final (String d, String m, String y) in <(String, String, String)>[
        ('31', '02', '2010'),
        ('30', '02', '2012'),
        ('31', '04', '2010'),
        ('31', '06', '2010'),
        ('31', '09', '2010'),
        ('31', '11', '2010'),
        ('00', '05', '2010'),
        ('32', '01', '2010'),
        ('15', '00', '2010'),
        ('15', '13', '2010'),
      ]) {
        final result = AgeVerificationService.evaluateRawInputs(
          dayText: d,
          monthText: m,
          yearText: y,
          referenceDate: refDate,
        );
        expect(result.isValid, isFalse, reason: 'Failed for $d/$m/$y');
        expect(result.error, DateOfBirthValidationError.invalidDate);
        expect(result.ageCategory, isNull);
      }
    });

    test('handles Gregorian leap years accurately (divisible by 4, 100, 400)',
        () {
      expect(AgeVerificationService.isLeapYear(2000), isTrue);
      expect(AgeVerificationService.isLeapYear(2024), isTrue);
      expect(AgeVerificationService.isLeapYear(2023), isFalse);
      expect(AgeVerificationService.isLeapYear(1900), isFalse);

      // 29/02/2000 and 29/02/2024 are valid leap dates
      final leap2000 = AgeVerificationService.evaluateRawInputs(
        dayText: '29',
        monthText: '02',
        yearText: '2000',
        referenceDate: refDate,
      );
      expect(leap2000.isValid, isTrue);
      expect(leap2000.calculatedAge, 26);
      expect(leap2000.ageCategory, AgeGateRepository.categoryOlder);

      final leap2024 = AgeVerificationService.evaluateRawInputs(
        dayText: '29',
        monthText: '02',
        yearText: '2024',
        referenceDate: refDate,
      );
      expect(leap2024.isValid, isTrue);
      expect(leap2024.calculatedAge, 2);
      expect(leap2024.ageCategory, AgeGateRepository.categoryChild);

      // 29/02/2023 and 29/02/1900 are NOT leap years
      final nonLeap2023 = AgeVerificationService.evaluateRawInputs(
        dayText: '29',
        monthText: '02',
        yearText: '2023',
        referenceDate: refDate,
      );
      expect(nonLeap2023.isValid, isFalse);
      expect(nonLeap2023.error, DateOfBirthValidationError.invalidDate);

      final nonLeap1900 = AgeVerificationService.evaluateRawInputs(
        dayText: '29',
        monthText: '02',
        yearText: '1900',
        referenceDate: refDate,
      );
      expect(nonLeap1900.isValid, isFalse);
      expect(nonLeap1900.error, DateOfBirthValidationError.invalidDate);
    });

    test('rejects future dates relative to local calendar date', () {
      for (final (String d, String m, String y) in <(String, String, String)>[
        ('16', '06', '2026'), // tomorrow
        ('01', '07', '2026'), // next month
        ('15', '06', '2027'), // next year
      ]) {
        final result = AgeVerificationService.evaluateRawInputs(
          dayText: d,
          monthText: m,
          yearText: y,
          referenceDate: refDate,
        );
        expect(result.isValid, isFalse);
        expect(result.error, DateOfBirthValidationError.futureDate);
        expect(result.ageCategory, isNull);
      }
    });

    test('rejects years before 1900 and accepts 1900', () {
      final before1900 = AgeVerificationService.evaluateRawInputs(
        dayText: '31',
        monthText: '12',
        yearText: '1899',
        referenceDate: refDate,
      );
      expect(before1900.isValid, isFalse);
      expect(before1900.error, DateOfBirthValidationError.invalidDate);

      final year1900 = AgeVerificationService.evaluateRawInputs(
        dayText: '01',
        monthText: '01',
        yearText: '1900',
        referenceDate: refDate,
      );
      expect(year1900.isValid, isTrue);
      expect(year1900.calculatedAge, 126);
      expect(year1900.ageCategory, AgeGateRepository.categoryOlder);
    });

    test('computes exact age boundaries: 0, 12, 13, 17, 18 and unborn birthday this year',
        () {
      // Born today (age 0) -> child
      final age0 = AgeVerificationService.evaluateRawInputs(
        dayText: '15',
        monthText: '06',
        yearText: '2026',
        referenceDate: refDate,
      );
      expect(age0.isValid, isTrue);
      expect(age0.calculatedAge, 0);
      expect(age0.ageCategory, AgeGateRepository.categoryChild);

      // Turns 13 tomorrow (birthday not yet reached -> age 12) -> child
      final age12NotYet13 = AgeVerificationService.evaluateRawInputs(
        dayText: '16',
        monthText: '06',
        yearText: '2013',
        referenceDate: refDate,
      );
      expect(age12NotYet13.isValid, isTrue);
      expect(age12NotYet13.calculatedAge, 12);
      expect(age12NotYet13.ageCategory, AgeGateRepository.categoryChild);

      // Turns 13 today -> teen
      final age13Today = AgeVerificationService.evaluateRawInputs(
        dayText: '15',
        monthText: '06',
        yearText: '2013',
        referenceDate: refDate,
      );
      expect(age13Today.isValid, isTrue);
      expect(age13Today.calculatedAge, 13);
      expect(age13Today.ageCategory, AgeGateRepository.categoryTeen);

      // Turns 18 tomorrow (birthday not yet reached -> age 17) -> teen
      final age17NotYet18 = AgeVerificationService.evaluateRawInputs(
        dayText: '16',
        monthText: '06',
        yearText: '2008',
        referenceDate: refDate,
      );
      expect(age17NotYet18.isValid, isTrue);
      expect(age17NotYet18.calculatedAge, 17);
      expect(age17NotYet18.ageCategory, AgeGateRepository.categoryTeen);

      // Turns 18 today -> older
      final age18Today = AgeVerificationService.evaluateRawInputs(
        dayText: '15',
        monthText: '06',
        yearText: '2008',
        referenceDate: refDate,
      );
      expect(age18Today.isValid, isTrue);
      expect(age18Today.calculatedAge, 18);
      expect(age18Today.ageCategory, AgeGateRepository.categoryOlder);

      // Single-digit day/month without leading zero works
      final singleDigits = AgeVerificationService.evaluateRawInputs(
        dayText: '5',
        monthText: '7',
        yearText: '2008',
        referenceDate: refDate,
      );
      expect(singleDigits.isValid, isTrue);
      expect(singleDigits.calculatedAge, 17);
      expect(singleDigits.ageCategory, AgeGateRepository.categoryTeen);
    });
  });
}
