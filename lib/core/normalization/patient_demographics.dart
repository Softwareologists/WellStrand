import 'package:equatable/equatable.dart';

enum PatientSex { male, female }

class PatientDemographics extends Equatable {
  const PatientDemographics({this.sex, this.birthDate, this.ageYears});

  final PatientSex? sex;
  final DateTime? birthDate;
  final double? ageYears;

  bool get hasAny => sex != null || birthDate != null || ageYears != null;

  double? ageDaysAt(DateTime asOf) {
    final dob = birthDate;
    if (dob != null) {
      final asOfDay = DateTime.utc(asOf.year, asOf.month, asOf.day);
      final birthDay = DateTime.utc(dob.year, dob.month, dob.day);
      final days = asOfDay.difference(birthDay).inDays;
      return days < 0 ? null : days.toDouble();
    }
    final years = ageYears;
    if (years != null && years >= 0 && years.isFinite) {
      return years * 365.25;
    }
    return null;
  }

  double? ageYearsAt(DateTime asOf) {
    final days = ageDaysAt(asOf);
    return days == null ? null : days / 365.25;
  }

  @override
  List<Object?> get props => [sex, birthDate, ageYears];
}
