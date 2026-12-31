import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/core/normalization/status_interpretation.dart';

void main() {
  test('flags a status from each source in order', () {
    expect(
      interpretStatus(
        value: 'Negative',
        printedFlag: 'H',
        referenceText: 'Negative',
      ),
      ObservationInterpretation.abnormal,
    );
    expect(
      interpretStatus(value: 'Positive', referenceText: 'Negative'),
      ObservationInterpretation.abnormal,
    );
    expect(
      interpretStatus(value: 'Nil', referenceText: 'Absent'),
      ObservationInterpretation.normal,
    );
    expect(
      interpretStatus(
        value: 'Trace',
        expectedStatus: expectedStatusOf(
          label: 'Glucose',
          specimen: Specimen.urine,
        ),
      ),
      ObservationInterpretation.abnormal,
    );
    expect(
      expectedStatusOf(label: 'Glucose', specimen: Specimen.blood),
      isNull,
    );
    expect(interpretStatus(value: 'Pale yellow'), isNull);
    expect(
      interpretStatus(value: 'Borderline'),
      ObservationInterpretation.abnormal,
    );
    expect(
      interpretStatus(value: 'Indeterminate'),
      ObservationInterpretation.abnormal,
    );
    expect(
      interpretStatus(value: 'Equivocal'),
      ObservationInterpretation.abnormal,
    );
    expect(
      interpretStatus(value: 'Borderline', printedFlag: 'N'),
      ObservationInterpretation.normal,
    );
  });
}
