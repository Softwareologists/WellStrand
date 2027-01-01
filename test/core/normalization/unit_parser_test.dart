import 'package:phr/core/normalization/reference_range_reader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/normalization/unit_parser.dart';

void main() {
  group('UnitParser.canonicalize', () {
    test('normalizes multiplication-format count units', () {
      expect(UnitParser.canonicalize('X 10^6/µL'), '10*6/uL');
      expect(UnitParser.canonicalize('x 10^3/μL'), '10*3/uL');
      expect(UnitParser.canonicalize('X 10³ / µL'), '10*3/uL');
      expect(UnitParser.canonicalize('× 10⁶ / µL'), '10*6/uL');
      expect(UnitParser.canonicalize('· 10⁹ / L'), '10*9/L');
      expect(UnitParser.canonicalize('• 10¹² / L'), '10*12/L');
      expect(UnitParser.canonicalize('10*3/uL'), '10*3/uL');
      expect(UnitParser.canonicalize('10^-3/uL'), '10*-3/uL');
      expect(UnitParser.canonicalize('10e3/uL'), '10*3/uL');
      expect(UnitParser.canonicalize('x 10e9/L'), '10*9/L');
      expect(UnitParser.canonicalize('x1e3/uL'), '10*3/uL');
      expect(UnitParser.canonicalize('E3/uL'), '10*3/uL');
      expect(UnitParser.canonicalize('X 103/uL'), '10*3/uL');
      expect(UnitParser.canonicalize('x106/uL'), '10*6/uL');
      expect(UnitParser.canonicalize('x109/L'), '10*9/L');
      expect(UnitParser.canonicalize('x1012/L'), '10*12/L');
      expect(UnitParser.canonicalize('(× 10³ / µL)'), '10*3/uL');
      expect(UnitParser.canonicalize('10^3 cells/uL'), '10*3/uL');
    });

    test('normalizes scaled physical units with dot notation', () {
      expect(UnitParser.canonicalize('(X 10^3 mg/dL)'), '10*3.mg/dL');
      expect(UnitParser.canonicalize('× 10³ mg/dL'), '10*3.mg/dL');
      expect(UnitParser.canonicalize('x10*2 U/L'), '10*2.U/L');
      expect(UnitParser.canonicalize('10^-3 g/L'), '10*-3.g/L');
      expect(UnitParser.canonicalize('10^3*mg/dL'), '10*3.mg/dL');
    });

    test('normalizes regional count multipliers and synonyms', () {
      expect(UnitParser.canonicalize('lakhs/cumm'), '10*5/uL');
      expect(UnitParser.canonicalize('lakh/cu.mm'), '10*5/uL');
      expect(UnitParser.canonicalize('lac/mm³'), '10*5/uL');
      expect(UnitParser.canonicalize('thou/cumm'), '10*3/uL');
      expect(UnitParser.canonicalize('thousand/µL'), '10*3/uL');
      expect(UnitParser.canonicalize('K/uL'), '10*3/uL');
      expect(UnitParser.canonicalize('mill/cu.mm'), '10*6/uL');
      expect(UnitParser.canonicalize('Million/cu.mm'), '10*6/uL');
      expect(UnitParser.canonicalize('M/uL'), '10*6/uL');
      expect(UnitParser.canonicalize('bill/L'), '10*9/L');
      expect(UnitParser.canonicalize('gm/dL'), 'g/dL');
      expect(UnitParser.canonicalize('mcg/dL'), 'ug/dL');
      expect(UnitParser.canonicalize('µgm/dL'), 'ug/dL');
      expect(UnitParser.canonicalize('µgms/mL'), 'ug/mL');
      expect(UnitParser.canonicalize('mgm/dL'), 'mg/dL');
      expect(UnitParser.canonicalize('µU/mL'), 'uIU/mL');
      expect(UnitParser.canonicalize('mU/L'), 'mIU/L');
      expect(UnitParser.canonicalize('µm³'), 'fL');
      expect(UnitParser.canonicalize('µm^3'), 'fL');
      expect(UnitParser.canonicalize('mm / hr'), 'mm/h');
      expect(UnitParser.canonicalize('mm/1sthr'), 'mm/h');
      expect(UnitParser.canonicalize('Cells/cu.mm'), '/uL');
      expect(UnitParser.canonicalize('mL/min/1.73 m²'), 'mL/min/1.73m2');
      expect(UnitParser.canonicalize('mL/min/1.73 m2'), 'mL/min/1.73m2');
      expect(UnitParser.canonicalize('IU/L'), 'U/L');
      expect(UnitParser.canonicalize('µIU/mL'), 'uIU/mL');
      expect(UnitParser.canonicalize('mEq/L'), 'mEq/L');
      expect(UnitParser.canonicalize('Ratio'), 'Ratio');
      expect(UnitParser.canonicalize('%'), '%');
      expect(UnitParser.canonicalize('inr'), 'Ratio');
      expect(UnitParser.canonicalize('G/L'), '10*9/L');
      expect(UnitParser.canonicalize('G/l'), '10*9/L');
      expect(UnitParser.canonicalize('T/L'), '10*12/L');
      expect(UnitParser.canonicalize('T/l'), '10*12/L');
      expect(UnitParser.canonicalize('g/L'), 'g/L');
      expect(UnitParser.canonicalize('g/l'), 'g/L');
      expect(UnitParser.canonicalize('mL/min/{1.73_m2}'), 'mL/min/1.73m2');
      expect(UnitParser.parse('1'), isNull);
      expect(UnitParser.canonicalize('1'), '1');
      expect(
        UnitParser.canonicalize('1', allowDimensionlessOne: true),
        'Ratio',
      );
      expect(UnitParser.canonicalize('103/uL'), '10*3/uL');
      expect(UnitParser.canonicalize('10x3/uL'), '10*3/uL');
      expect(UnitParser.canonicalize('109/L'), '10*9/L');
      expect(UnitParser.canonicalize('10x9/L'), '10*9/L');
      expect(UnitParser.canonicalize('106/uL'), '10*6/uL');
      expect(UnitParser.canonicalize('1012/L'), '10*12/L');
      expect(UnitParser.parse('103/80'), isNull);
    });
  });

  group('UnitParser range and bound parsing', () {
    test('parses leading-decimal bounds and tri-state range units', () {
      expect(UnitParser.parseNumericBound('<.01'), (
        value: 0.01,
        boundKind: BoundKind.lt,
      ));
      expect(UnitParser.parseNumericBound('>= 60 mL/min/1.73m2'), (
        value: 60.0,
        boundKind: BoundKind.gte,
      ));

      final pairNoSpace = ReferenceRangeReader.limits('70-99mg/dL');
      expect(pairNoSpace.kind, RangeKind.pair);
      expect(pairNoSpace.low, 70);
      expect(pairNoSpace.high, 99);
      expect(pairNoSpace.unitResult, (
        status: RangeUnitStatus.known,
        unit: 'mg/dL',
      ));

      final upperNoSpace = ReferenceRangeReader.limits('<200mg/dL');
      expect(upperNoSpace.kind, RangeKind.upper);
      expect(upperNoSpace.high, 200);
      expect(upperNoSpace.inclusive, isFalse);
      expect(upperNoSpace.unitResult, (
        status: RangeUnitStatus.known,
        unit: 'mg/dL',
      ));

      expect(ReferenceRangeReader.limits('4.0-11.0 K/mcL').unitResult, (
        status: RangeUnitStatus.known,
        unit: '10*3/uL',
      ));
      expect(
        ReferenceRangeReader.limits('4.0-11.0 bogus/xyz').unitResult.status,
        RangeUnitStatus.unknown,
      );
      expect(
        ReferenceRangeReader.limits('70-99 normal').unitResult.status,
        RangeUnitStatus.none,
      );
      expect(
        ReferenceRangeReader.limits('70-99').unitResult.status,
        RangeUnitStatus.none,
      );
    });
  });

  group('UnitParser.looksLikeUnit', () {
    test('accepts valid units and rejects noise and range bands', () {
      expect(UnitParser.looksLikeUnit('(X 10^3 mg/dL)'), isTrue);
      expect(UnitParser.looksLikeUnit('X 10³ / µL'), isTrue);
      expect(UnitParser.looksLikeUnit('lakhs/cumm'), isTrue);
      expect(UnitParser.looksLikeUnit('mm / hr'), isTrue);
      expect(UnitParser.looksLikeUnit('mL/min/1.73 m2'), isTrue);

      expect(UnitParser.looksLikeUnit('X'), isFalse);
      expect(UnitParser.looksLikeUnit('x-ray'), isFalse);
      expect(UnitParser.looksLikeUnit('100 to 125'), isFalse);
      expect(UnitParser.looksLikeUnit('70 - 100'), isFalse);
      expect(UnitParser.looksLikeUnit('H'), isFalse);
      expect(UnitParser.looksLikeUnit('HIGH'), isFalse);
      expect(UnitParser.looksLikeUnit('Adult: 17-43'), isFalse);
      expect(UnitParser.looksLikeUnit('mg/dl to 125 mg/dl'), isFalse);
      expect(UnitParser.parse('m/s')?.exponent10, isNull);
    });
  });

  group('UnitParser.unitFamily and isCountUnit', () {
    test(
      'derives unit families dimensionally without misclassifying scaled units',
      () {
        expect(UnitParser.unitFamily('X 10³ / µL'), 'count');
        expect(UnitParser.unitFamily('lakhs/cumm'), 'count');
        expect(UnitParser.unitFamily('(X 10^3 mg/dL)'), 'mass_vol');
        expect(UnitParser.unitFamily('gm/dL'), 'mass_vol');
        expect(UnitParser.unitFamily('mEq/L'), 'molar_vol');
        expect(UnitParser.unitFamily('10*2.U/L'), 'activity');
        expect(UnitParser.unitFamily('mm / hr'), 'rate');
        expect(UnitParser.unitFamily('mL/min/1.73 m²'), 'egfr');
        expect(UnitParser.unitFamily('%'), 'percent');

        expect(UnitParser.isCountUnit('X 10³ / µL'), isTrue);
        expect(UnitParser.isCountUnit('lakhs/cumm'), isTrue);
        expect(UnitParser.isCountUnit('Cells/cu.mm'), isTrue);
        expect(UnitParser.isCountUnit('/hpf'), isTrue);
        expect(UnitParser.isCountUnit('(X 10^3 mg/dL)'), isFalse);
        expect(UnitParser.isCountUnit('10*3.mg/dL'), isFalse);
        expect(UnitParser.isCountUnit('mg/dL'), isFalse);
      },
    );
  });

  test('reads numbers and ranges of 1000 and more without a comma', () {
    expect(UnitParser.parseNumericBound('1500').value, 1500);
    expect(UnitParser.parseNumericBound('1000.5').value, 1000.5);
    expect(UnitParser.parseNumericBound('1,500').value, 1500);
    expect(UnitParser.parseNumericBound('1,50,000').value, 150000);
    final censored = UnitParser.parseValueWithOptionalUnit('>2000 pg/mL')!;
    expect((censored.value, censored.unit), (2000, 'pg/mL'));

    final pair = ReferenceRangeReader.limits('150000 - 450000 /uL');
    expect((pair.low, pair.high), (150000, 450000));
    expect(pair.unitResult.unit, '/uL');
    expect(ReferenceRangeReader.limits('<= 1500 pg/mL').high, 1500);
  });
}
