import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/normalization/ucum_converter.dart';
import 'package:phr/core/utils/result.dart';

void main() {
  const converter = UcumConverter();

  double converted(double value, String from, String to, {double? molarMass}) {
    final result = converter.convert(
      value,
      from: from,
      to: to,
      molarMassGPerMol: molarMass,
    );
    return (result as Success<double>).value;
  }

  test('converts lab units by prefix and dimension', () {
    expect(converted(1, 'g/L', 'mg/dL'), closeTo(100, 1e-9));
    expect(converted(7.5, '10*3/uL', '10*9/L'), closeTo(7.5, 1e-9));
    expect(converted(7.5, 'x10^3/uL', '10^9/L'), closeTo(7.5, 1e-9));
    expect(converted(2.5, 'uIU/mL', 'mIU/L'), closeTo(2.5, 1e-9));
    expect(
      converted(88.4, 'µmol/L', 'mg/dL', molarMass: 113.12),
      closeTo(1.0, 0.01),
    );
    expect(converted(3, '/hpf', '/hpf'), 3);
    expect(converted(0.1, '(X 10^3 mg/dL)', 'mg/dL'), closeTo(100, 1e-9));
    expect(converted(0.1, '(X 10^3 mg/dL)', 'g/dL'), closeTo(0.1, 1e-9));
    expect(converted(8.07, 'X 10³ / µL', '10*9/L'), closeTo(8.07, 1e-9));
    expect(converted(1.52, 'lakhs/cumm', '10*3/uL'), closeTo(152, 1e-9));
    expect(converted(7.51, 'gm/dL', 'g/dL'), closeTo(7.51, 1e-9));
  });

  test('refuses conversions it cannot justify', () {
    expect(
      converter.convert(100, from: 'mg/dL', to: 'mmol/L').isFailure,
      isTrue,
    );
    expect(converter.convert(100, from: 'mg/dL', to: 'U/L').isFailure, isTrue);
    expect(converter.convert(3, from: '/hpf', to: '/uL').isFailure, isTrue);
    expect(
      converter.convert(140, from: 'mEq/L', to: 'mmol/L').isFailure,
      isTrue,
    );
  });
}
