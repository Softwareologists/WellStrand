import 'package:phr/core/normalization/blood_glucose_loinc_codes.dart';
import 'package:phr/core/normalization/non_blood_loinc_codes.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/core/normalization/ucum_converter.dart';
import 'package:phr/core/normalization/unit_parser.dart';
import 'package:phr/core/utils/result.dart';

enum ClinicalPolarity { highOnly, lowOnly, both }

class CriticalBounds {
  const CriticalBounds({this.low, this.high});

  final double? low;
  final double? high;
}

typedef ClinicalUnitConverter = double Function(double value);

class ClinicalMetricRule {
  const ClinicalMetricRule({
    required this.primaryCode,
    this.alternateCodes = const [],
    required this.canonicalUnit,
    this.nameAliases = const [],
    required this.polarity,
    this.criticalBounds,
    this.molarMassGPerMol,
    this.allowsUnitless = false,
    this.isHdl = false,
    this.toCanonicalConverters = const {},
    this.fromCanonicalConverters = const {},
  });

  final String primaryCode;
  final List<String> alternateCodes;
  final String canonicalUnit;
  final List<String> nameAliases;
  final ClinicalPolarity polarity;
  final CriticalBounds? criticalBounds;
  final double? molarMassGPerMol;
  final bool allowsUnitless;
  final bool isHdl;
  final Map<String, ClinicalUnitConverter> toCanonicalConverters;
  final Map<String, ClinicalUnitConverter> fromCanonicalConverters;
}

typedef ClinicalConversion = ({double value, bool compatible});

double _identity(double v) => v;

ClinicalUnitConverter _scale(double factor) =>
    (double v) => v * factor;

ClinicalUnitConverter _invScale(double factor) =>
    (double v) => v / factor;

Map<String, ClinicalUnitConverter> _toConv(Map<String, double> factors) => {
  for (final entry in factors.entries) entry.key: _scale(entry.value),
};

Map<String, ClinicalUnitConverter> _fromConv(Map<String, double> factors) => {
  for (final entry in factors.entries) entry.key: _invScale(entry.value),
};

const Map<String, double> _wbcFactors = {
  '10*3/uL': 1.0,
  '10*3/mm3': 1.0,
  '10*9/L': 1.0,
  '/uL': 0.001,
  '/mm3': 0.001,
};

/// `10*9/L` is how `G/L` parses. Hemoglobin is never a count, so an all-caps
/// report means grams.
const Map<String, double> _hgbFactors = {
  'g/dL': 1.0,
  'g/L': 0.1,
  '10*9/L': 0.1,
  'mmol/L': 1.6114,
};

const Map<String, double> _hctFactors = {
  '%': 1.0,
  'L/L': 100.0,
  'Ratio': 100.0,
};

const Map<String, double> _glucoseFactors = {'mg/dL': 1.0, 'mmol/L': 18.0182};

const Map<String, double> _egfrFactors = {'mL/min/1.73m2': 1.0, 'mL/min': 1.0};

const Map<String, double> _creatinineFactors = {
  'mg/dL': 1.0,
  'umol/L': 1.0 / 88.4,
};

const Map<String, double> _bunFactors = {'mg/dL': 1.0, 'mmol/L': 2.801};

const Map<String, double> _electrolyteFactors = {'mmol/L': 1.0, 'mEq/L': 1.0};

const Map<String, double> _calciumFactors = {'mg/dL': 1.0, 'mmol/L': 4.008};

const Map<String, double> _magnesiumFactors = {'mg/dL': 1.0, 'mmol/L': 2.4305};

const Map<String, double> _inrFactors = {'Ratio': 1.0};

const Map<String, double> _lactateFactors = {
  'mmol/L': 1.0,
  'mg/dL': 1.0 / 9.008,
};

const Map<String, double> _triglycerideFactors = {
  'mg/dL': 1.0,
  'mmol/L': 88.57,
};

const Map<String, double> _cholesterolFactors = {'mg/dL': 1.0, 'mmol/L': 38.67};

const Map<String, double> _tshFactors = {'uIU/mL': 1.0, 'mIU/L': 1.0};

const Map<String, double> _freeT4Factors = {
  'ng/dL': 1.0,
  'pmol/L': 1.0 / 12.87,
};

const Map<String, double> _enzymeFactors = {'U/L': 1.0};

const Map<String, double> _bilirubinFactors = {
  'mg/dL': 1.0,
  'umol/L': 1.0 / 17.1,
};

const Map<String, double> _troponinFactors = {
  'ng/mL': 1.0,
  'ug/L': 1.0,
  'ng/L': 0.001,
  'pg/mL': 0.001,
};

const Map<String, double> _bnpFactors = {'pg/mL': 1.0, 'ng/L': 1.0};

const Map<String, double> _percentOnlyFactors = {'%': 1.0};

double _hba1cMmolMolToPercent(double v) => 0.09148 * v + 2.152;
double _hba1cPercentToMmolMol(double v) => (v - 2.152) / 0.09148;

final Map<String, ClinicalUnitConverter> _hba1cToCanonical = {
  '%': _identity,
  'mmol/mol': _hba1cMmolMolToPercent,
};

final Map<String, ClinicalUnitConverter> _hba1cFromCanonical = {
  '%': _identity,
  'mmol/mol': _hba1cPercentToMmolMol,
};

abstract final class ClinicalMetadataRegistry {
  static const double extremeHighHdlMgDl = 100.0;

  static final List<ClinicalMetricRule> rules = [
    // Glucose
    ClinicalMetricRule(
      primaryCode: '2345-7',
      alternateCodes: bloodGlucoseLoincCodes,
      canonicalUnit: 'mg/dL',
      nameAliases: const [
        'fasting glucose',
        'fasting blood sugar',
        'blood glucose',
        'plasma glucose',
        'serum glucose',
        'glucose',
      ],
      polarity: ClinicalPolarity.both,
      criticalBounds: const CriticalBounds(low: 50.0, high: 400.0),
      molarMassGPerMol: 180.16,
      toCanonicalConverters: _toConv(_glucoseFactors),
      fromCanonicalConverters: _fromConv(_glucoseFactors),
    ),
    // HbA1c
    ClinicalMetricRule(
      primaryCode: '4548-4',
      alternateCodes: const ['17856-6'],
      canonicalUnit: '%',
      nameAliases: const [
        'hemoglobin a1c',
        'glycated hemoglobin',
        'hba1c',
        'a1c',
      ],
      polarity: ClinicalPolarity.both,
      toCanonicalConverters: _hba1cToCanonical,
      fromCanonicalConverters: _hba1cFromCanonical,
    ),
    // Creatinine Clearance must precede Creatinine for longest-first matching.
    ClinicalMetricRule(
      primaryCode: '2164-2',
      alternateCodes: const ['35591-7'],
      canonicalUnit: 'mL/min/1.73m2',
      nameAliases: const ['creatinine clearance', 'crcl'],
      polarity: ClinicalPolarity.lowOnly,
      toCanonicalConverters: _toConv(_egfrFactors),
      fromCanonicalConverters: _fromConv(_egfrFactors),
    ),
    // eGFR
    ClinicalMetricRule(
      primaryCode: '33914-3',
      alternateCodes: const [
        '98979-8',
        '62238-1',
        '48643-1',
        '48642-3',
        '50044-7',
        '50210-4',
        '69405-9',
        '70969-1',
        '77147-7',
        '88293-6',
        '88294-4',
      ],
      canonicalUnit: 'mL/min/1.73m2',
      nameAliases: const ['estimated gfr', 'egfr', 'gfr'],
      polarity: ClinicalPolarity.lowOnly,
      criticalBounds: const CriticalBounds(low: 15.0),
      allowsUnitless: true,
      toCanonicalConverters: _toConv(_egfrFactors),
      fromCanonicalConverters: _fromConv(_egfrFactors),
    ),
    // Creatinine (serum)
    ClinicalMetricRule(
      primaryCode: '2160-0',
      alternateCodes: const [
        '38483-4',
        '14682-9',
        '21232-4',
        '59826-8',
        '11041-1',
        '11042-9',
        '16188-5',
        '40248-7',
      ],
      canonicalUnit: 'mg/dL',
      nameAliases: const ['serum creatinine', 'creatinine'],
      polarity: ClinicalPolarity.highOnly,
      criticalBounds: const CriticalBounds(high: 5.0),
      molarMassGPerMol: 113.12,
      toCanonicalConverters: _toConv(_creatinineFactors),
      fromCanonicalConverters: _fromConv(_creatinineFactors),
    ),
    // BUN
    ClinicalMetricRule(
      primaryCode: '3094-0',
      alternateCodes: const [
        '6299-2',
        '14937-7',
        '59570-2',
        '12961-9',
        '12962-7',
        '12963-5',
        '11064-3',
        '11065-0',
      ],
      canonicalUnit: 'mg/dL',
      nameAliases: const ['blood urea nitrogen', 'bun'],
      polarity: ClinicalPolarity.highOnly,
      criticalBounds: const CriticalBounds(high: 100.0),
      toCanonicalConverters: _toConv(_bunFactors),
      fromCanonicalConverters: _fromConv(_bunFactors),
    ),
    // Hemoglobin
    ClinicalMetricRule(
      primaryCode: '718-7',
      alternateCodes: const [
        '20509-6',
        '14775-1',
        '30313-1',
        '30350-3',
        '30351-1',
        '30352-9',
        '55782-7',
        '59260-0',
        '76768-1',
        '76769-9',
        '48725-6',
      ],
      canonicalUnit: 'g/dL',
      nameAliases: const ['hemoglobin', 'haemoglobin', 'hgb'],
      polarity: ClinicalPolarity.both,
      criticalBounds: const CriticalBounds(low: 7.0, high: 20.0),
      toCanonicalConverters: _toConv(_hgbFactors),
      fromCanonicalConverters: _fromConv(_hgbFactors),
    ),
    // Hematocrit
    ClinicalMetricRule(
      primaryCode: '4544-3',
      alternateCodes: const ['20570-8', '31100-1', '71833-8'],
      canonicalUnit: '%',
      nameAliases: const ['hematocrit', 'haematocrit', 'hct'],
      polarity: ClinicalPolarity.both,
      criticalBounds: const CriticalBounds(low: 20.0, high: 60.0),
      toCanonicalConverters: _toConv(_hctFactors),
      fromCanonicalConverters: _fromConv(_hctFactors),
    ),
    // RBC
    const ClinicalMetricRule(
      primaryCode: '789-8',
      canonicalUnit: '10*6/uL',
      nameAliases: ['red blood cell count', 'rbc'],
      polarity: ClinicalPolarity.both,
    ),
    // WBC
    ClinicalMetricRule(
      primaryCode: '6690-2',
      alternateCodes: const [
        '26464-8',
        '49498-9',
        '804-5',
        '12227-5',
        '33256-9',
      ],
      canonicalUnit: '10*3/uL',
      nameAliases: const ['white blood cell count', 'leukocytes', 'wbc'],
      polarity: ClinicalPolarity.both,
      criticalBounds: const CriticalBounds(low: 2.0, high: 30.0),
      toCanonicalConverters: _toConv(_wbcFactors),
      fromCanonicalConverters: _fromConv(_wbcFactors),
    ),
    // Platelets
    ClinicalMetricRule(
      primaryCode: '777-3',
      alternateCodes: const ['26515-7', '13056-7', '49497-1', '778-1'],
      canonicalUnit: '10*3/uL',
      nameAliases: const ['platelet count', 'platelets', 'plt'],
      polarity: ClinicalPolarity.both,
      criticalBounds: const CriticalBounds(low: 50.0, high: 1000.0),
      toCanonicalConverters: _toConv(_wbcFactors),
      fromCanonicalConverters: _fromConv(_wbcFactors),
    ),
    // Electrolytes
    ClinicalMetricRule(
      primaryCode: '2823-3',
      alternateCodes: const [
        '6298-4',
        '32713-0',
        '39789-3',
        '39790-1',
        '41656-0',
        '29349-8',
      ],
      canonicalUnit: 'mmol/L',
      nameAliases: const ['potassium'],
      polarity: ClinicalPolarity.both,
      criticalBounds: const CriticalBounds(low: 2.8, high: 6.0),
      toCanonicalConverters: _toConv(_electrolyteFactors),
      fromCanonicalConverters: _fromConv(_electrolyteFactors),
    ),
    ClinicalMetricRule(
      primaryCode: '2951-2',
      alternateCodes: const [
        '2947-0',
        '32717-1',
        '39791-9',
        '39792-7',
        '41657-8',
      ],
      canonicalUnit: 'mmol/L',
      nameAliases: const ['sodium'],
      polarity: ClinicalPolarity.both,
      criticalBounds: const CriticalBounds(low: 120.0, high: 160.0),
      toCanonicalConverters: _toConv(_electrolyteFactors),
      fromCanonicalConverters: _fromConv(_electrolyteFactors),
    ),
    ClinicalMetricRule(
      primaryCode: '2075-0',
      alternateCodes: const ['2069-3', '41649-5', '41650-3', '51590-8'],
      canonicalUnit: 'mmol/L',
      nameAliases: const ['chloride'],
      polarity: ClinicalPolarity.both,
      criticalBounds: const CriticalBounds(low: 80.0, high: 120.0),
      toCanonicalConverters: _toConv(_electrolyteFactors),
      fromCanonicalConverters: _fromConv(_electrolyteFactors),
    ),
    ClinicalMetricRule(
      primaryCode: '2028-9',
      alternateCodes: const [
        '1959-6',
        '1960-4',
        '1961-2',
        '1963-8',
        '14627-4',
        '19229-4',
        '16551-4',
        '19223-7',
        '2026-3',
        '2027-1',
        '20565-8',
        '34728-6',
        '41647-9',
        '48391-7',
        '51781-3',
        '57920-1',
      ],
      canonicalUnit: 'mmol/L',
      nameAliases: const ['bicarbonate', 'co2'],
      polarity: ClinicalPolarity.both,
      criticalBounds: const CriticalBounds(low: 10.0, high: 40.0),
      toCanonicalConverters: _toConv(_electrolyteFactors),
      fromCanonicalConverters: _fromConv(_electrolyteFactors),
    ),
    ClinicalMetricRule(
      primaryCode: '17861-6',
      alternateCodes: const [
        '1996-8',
        '2000-8',
        '49765-1',
        '29265-6',
        '46099-8',
      ],
      canonicalUnit: 'mg/dL',
      nameAliases: const ['calcium'],
      polarity: ClinicalPolarity.both,
      criticalBounds: const CriticalBounds(low: 6.0, high: 13.0),
      toCanonicalConverters: _toConv(_calciumFactors),
      fromCanonicalConverters: _fromConv(_calciumFactors),
    ),
    ClinicalMetricRule(
      primaryCode: '19123-9',
      alternateCodes: const ['21377-7', '2601-3'],
      canonicalUnit: 'mg/dL',
      nameAliases: const ['magnesium'],
      polarity: ClinicalPolarity.both,
      criticalBounds: const CriticalBounds(low: 1.0, high: 4.7),
      toCanonicalConverters: _toConv(_magnesiumFactors),
      fromCanonicalConverters: _fromConv(_magnesiumFactors),
    ),
    // Coagulation
    ClinicalMetricRule(
      primaryCode: '6301-6',
      alternateCodes: const ['34714-6', '38875-1', '46418-0'],
      canonicalUnit: 'Ratio',
      nameAliases: const ['inr'],
      polarity: ClinicalPolarity.both,
      criticalBounds: const CriticalBounds(high: 5.0),
      allowsUnitless: true,
      toCanonicalConverters: _toConv(_inrFactors),
      fromCanonicalConverters: _fromConv(_inrFactors),
    ),
    // Lactate
    ClinicalMetricRule(
      primaryCode: '2524-7',
      alternateCodes: const [
        '32693-4',
        '14118-4',
        '19239-3',
        '19240-1',
        '2518-9',
        '2519-7',
        '30241-4',
        '30242-2',
        '32132-3',
        '32133-1',
        '51829-0',
        '59032-3',
      ],
      canonicalUnit: 'mmol/L',
      nameAliases: const ['lactic acid', 'lactate'],
      polarity: ClinicalPolarity.highOnly,
      criticalBounds: const CriticalBounds(high: 4.0),
      toCanonicalConverters: _toConv(_lactateFactors),
      fromCanonicalConverters: _fromConv(_lactateFactors),
    ),
    // Lipids (non-HDL / ratios before HDL so longest-first never hits HDL)
    const ClinicalMetricRule(
      primaryCode: '9830-1',
      canonicalUnit: 'Ratio',
      nameAliases: [
        'cholesterol/hdl',
        'chol/hdl',
        'tc/hdl',
        'tc:hdl',
        'ldl/hdl',
      ],
      polarity: ClinicalPolarity.highOnly,
    ),
    ClinicalMetricRule(
      primaryCode: '43396-1',
      canonicalUnit: 'mg/dL',
      nameAliases: const ['non-hdl', 'non hdl', 'nonhdl'],
      polarity: ClinicalPolarity.highOnly,
      molarMassGPerMol: 386.65,
      toCanonicalConverters: _toConv(_cholesterolFactors),
      fromCanonicalConverters: _fromConv(_cholesterolFactors),
    ),
    ClinicalMetricRule(
      primaryCode: '2093-3',
      canonicalUnit: 'mg/dL',
      nameAliases: const ['total cholesterol'],
      polarity: ClinicalPolarity.highOnly,
      molarMassGPerMol: 386.65,
      toCanonicalConverters: _toConv(_cholesterolFactors),
      fromCanonicalConverters: _fromConv(_cholesterolFactors),
    ),
    ClinicalMetricRule(
      primaryCode: '13457-7',
      alternateCodes: const ['2089-1'],
      canonicalUnit: 'mg/dL',
      nameAliases: const ['ldl cholesterol', 'ldl'],
      polarity: ClinicalPolarity.highOnly,
      molarMassGPerMol: 386.65,
      toCanonicalConverters: _toConv(_cholesterolFactors),
      fromCanonicalConverters: _fromConv(_cholesterolFactors),
    ),
    ClinicalMetricRule(
      primaryCode: '2085-9',
      canonicalUnit: 'mg/dL',
      nameAliases: const ['hdl cholesterol', 'hdl'],
      polarity: ClinicalPolarity.lowOnly,
      molarMassGPerMol: 386.65,
      isHdl: true,
      toCanonicalConverters: _toConv(_cholesterolFactors),
      fromCanonicalConverters: _fromConv(_cholesterolFactors),
    ),
    ClinicalMetricRule(
      primaryCode: '2571-8',
      alternateCodes: const [
        '12951-0',
        '14927-8',
        '3043-7',
        '70218-3',
        '1644-4',
        '3048-6',
      ],
      canonicalUnit: 'mg/dL',
      nameAliases: const ['triglycerides'],
      polarity: ClinicalPolarity.highOnly,
      criticalBounds: const CriticalBounds(high: 1000.0),
      molarMassGPerMol: 885.7,
      toCanonicalConverters: _toConv(_triglycerideFactors),
      fromCanonicalConverters: _fromConv(_triglycerideFactors),
    ),
    // Liver & Pancreas
    ClinicalMetricRule(
      primaryCode: '1742-6',
      alternateCodes: const ['1743-4', '1744-2', '76625-3'],
      canonicalUnit: 'U/L',
      nameAliases: const ['alt'],
      polarity: ClinicalPolarity.highOnly,
      criticalBounds: const CriticalBounds(high: 1000.0),
      toCanonicalConverters: _toConv(_enzymeFactors),
      fromCanonicalConverters: _fromConv(_enzymeFactors),
    ),
    ClinicalMetricRule(
      primaryCode: '1920-8',
      alternateCodes: const ['30239-8'],
      canonicalUnit: 'U/L',
      nameAliases: const ['ast'],
      polarity: ClinicalPolarity.highOnly,
      criticalBounds: const CriticalBounds(high: 1000.0),
      toCanonicalConverters: _toConv(_enzymeFactors),
      fromCanonicalConverters: _fromConv(_enzymeFactors),
    ),
    ClinicalMetricRule(
      primaryCode: '6768-6',
      canonicalUnit: 'U/L',
      nameAliases: const ['alkaline phosphatase', 'alp'],
      polarity: ClinicalPolarity.both,
      toCanonicalConverters: _toConv(_enzymeFactors),
      fromCanonicalConverters: _fromConv(_enzymeFactors),
    ),
    ClinicalMetricRule(
      primaryCode: '3040-3',
      canonicalUnit: 'U/L',
      nameAliases: const ['lipase'],
      polarity: ClinicalPolarity.highOnly,
      criticalBounds: const CriticalBounds(high: 600.0),
      toCanonicalConverters: _toConv(_enzymeFactors),
      fromCanonicalConverters: _fromConv(_enzymeFactors),
    ),
    ClinicalMetricRule(
      primaryCode: '1975-2',
      alternateCodes: const ['14631-6', '42719-5'],
      canonicalUnit: 'mg/dL',
      nameAliases: const ['total bilirubin'],
      polarity: ClinicalPolarity.highOnly,
      criticalBounds: const CriticalBounds(high: 12.0),
      molarMassGPerMol: 584.66,
      toCanonicalConverters: _toConv(_bilirubinFactors),
      fromCanonicalConverters: _fromConv(_bilirubinFactors),
    ),
    ClinicalMetricRule(
      primaryCode: '1968-7',
      canonicalUnit: 'mg/dL',
      nameAliases: const ['direct bilirubin'],
      polarity: ClinicalPolarity.highOnly,
      molarMassGPerMol: 584.66,
      toCanonicalConverters: _toConv(_bilirubinFactors),
      fromCanonicalConverters: _fromConv(_bilirubinFactors),
    ),
    // Cardiac
    ClinicalMetricRule(
      primaryCode: '10839-9',
      alternateCodes: const ['42757-5', '49563-0'],
      canonicalUnit: 'ng/mL',
      nameAliases: const ['troponin i', 'troponin'],
      polarity: ClinicalPolarity.highOnly,
      criticalBounds: const CriticalBounds(high: 0.4),
      toCanonicalConverters: _toConv(_troponinFactors),
      fromCanonicalConverters: _fromConv(_troponinFactors),
    ),
    ClinicalMetricRule(
      primaryCode: '30934-4',
      alternateCodes: const ['42637-9'],
      canonicalUnit: 'pg/mL',
      nameAliases: const ['nt-probnp', 'bnp'],
      polarity: ClinicalPolarity.highOnly,
      criticalBounds: const CriticalBounds(high: 400.0),
      toCanonicalConverters: _toConv(_bnpFactors),
      fromCanonicalConverters: _fromConv(_bnpFactors),
    ),
    // Thyroid
    ClinicalMetricRule(
      primaryCode: '3016-3',
      alternateCodes: const ['11579-0', '11580-8', '3015-5', '14999-7'],
      canonicalUnit: 'uIU/mL',
      nameAliases: const ['tsh'],
      polarity: ClinicalPolarity.both,
      criticalBounds: const CriticalBounds(high: 50.0),
      toCanonicalConverters: _toConv(_tshFactors),
      fromCanonicalConverters: _fromConv(_tshFactors),
    ),
    ClinicalMetricRule(
      primaryCode: '3024-7',
      alternateCodes: const ['14920-3', '6892-4'],
      canonicalUnit: 'ng/dL',
      nameAliases: const ['free t4'],
      polarity: ClinicalPolarity.both,
      criticalBounds: const CriticalBounds(low: 0.3, high: 4.0),
      toCanonicalConverters: _toConv(_freeT4Factors),
      fromCanonicalConverters: _fromConv(_freeT4Factors),
    ),
    const ClinicalMetricRule(
      primaryCode: '3051-0',
      canonicalUnit: 'pg/mL',
      nameAliases: ['free t3'],
      polarity: ClinicalPolarity.both,
    ),
    // Inflammation / Metabolic / Iron / Vitamins
    const ClinicalMetricRule(
      primaryCode: '3084-1',
      canonicalUnit: 'mg/dL',
      nameAliases: ['uric acid'],
      polarity: ClinicalPolarity.highOnly,
    ),
    const ClinicalMetricRule(
      primaryCode: '1988-5',
      alternateCodes: ['30522-7'],
      canonicalUnit: 'mg/L',
      nameAliases: ['c-reactive protein', 'hs-crp', 'crp'],
      polarity: ClinicalPolarity.highOnly,
    ),
    const ClinicalMetricRule(
      primaryCode: '4537-7',
      canonicalUnit: 'mm/h',
      nameAliases: ['esr'],
      polarity: ClinicalPolarity.highOnly,
    ),
    const ClinicalMetricRule(
      primaryCode: '2276-4',
      canonicalUnit: 'ng/mL',
      nameAliases: ['ferritin'],
      polarity: ClinicalPolarity.both,
    ),
    const ClinicalMetricRule(
      primaryCode: '2498-4',
      canonicalUnit: 'ug/dL',
      nameAliases: ['iron'],
      polarity: ClinicalPolarity.both,
    ),
    const ClinicalMetricRule(
      primaryCode: '1989-3',
      canonicalUnit: 'ng/mL',
      nameAliases: ['vitamin d'],
      polarity: ClinicalPolarity.both,
    ),
    const ClinicalMetricRule(
      primaryCode: '2132-9',
      canonicalUnit: 'pg/mL',
      nameAliases: ['vitamin b12'],
      polarity: ClinicalPolarity.both,
    ),
    // Vitals & Percent-only helper
    ClinicalMetricRule(
      primaryCode: '59408-5',
      canonicalUnit: '%',
      nameAliases: const ['oxygen saturation', 'spo2'],
      polarity: ClinicalPolarity.lowOnly,
      toCanonicalConverters: _toConv(_percentOnlyFactors),
      fromCanonicalConverters: _fromConv(_percentOnlyFactors),
    ),
    // Urine dipstick tests, listed so their names never reach a blood rule.
    const ClinicalMetricRule(
      primaryCode: '5792-7',
      canonicalUnit: '',
      polarity: ClinicalPolarity.both,
    ),
    const ClinicalMetricRule(
      primaryCode: '5797-6',
      canonicalUnit: '',
      polarity: ClinicalPolarity.both,
    ),
    const ClinicalMetricRule(
      primaryCode: '5804-0',
      canonicalUnit: '',
      polarity: ClinicalPolarity.both,
    ),
    const ClinicalMetricRule(
      primaryCode: '5794-3',
      canonicalUnit: '',
      polarity: ClinicalPolarity.both,
    ),
    const ClinicalMetricRule(
      primaryCode: '5802-4',
      canonicalUnit: '',
      polarity: ClinicalPolarity.both,
    ),
  ];

  static final Map<String, ClinicalMetricRule> _byCode = _buildCodeIndex();
  static final Map<String, ClinicalMetricRule> _byExactAlias =
      _buildAliasIndex();
  static final List<(String alias, ClinicalMetricRule rule)> _sortedAliases =
      _buildSortedAliases();
  static final Map<String, RegExp> _aliasRegexByTerm = {
    for (final (alias, _) in _sortedAliases)
      alias: RegExp('\\b${RegExp.escape(alias)}\\b(?!-\\d)'),
  };

  static Map<String, ClinicalMetricRule> _buildCodeIndex() {
    final map = <String, ClinicalMetricRule>{};
    for (final rule in rules) {
      map[rule.primaryCode.toLowerCase()] = rule;
      for (final alt in rule.alternateCodes) {
        map[alt.toLowerCase()] = rule;
      }
    }
    return map;
  }

  static Map<String, ClinicalMetricRule> _buildAliasIndex() {
    final map = <String, ClinicalMetricRule>{};
    for (final rule in rules) {
      for (final alias in rule.nameAliases) {
        map[alias.toLowerCase()] = rule;
      }
    }
    return map;
  }

  static List<(String, ClinicalMetricRule)> _buildSortedAliases() {
    final list = <(String, ClinicalMetricRule)>[];
    for (final rule in rules) {
      for (final alias in rule.nameAliases) {
        list.add((alias.toLowerCase(), rule));
      }
    }
    list.sort((a, b) => b.$1.length.compareTo(a.$1.length));
    return list;
  }

  /// The rule for a test: by its code, or by its name when the code has no
  /// rule and is not known to come from another specimen than blood.
  static ClinicalMetricRule? lookup({String? code, String? name}) {
    final byCode = _byCode[code?.trim().toLowerCase() ?? ''];
    if (byCode != null) return byCode;
    final nameKey = _nameKey(name);
    if (nameKey.isEmpty ||
        !_isBloodOrUnknown(specimenForCode(code)) ||
        !_isBloodOrUnknown(Specimen.namedIn(nameKey))) {
      return null;
    }
    final exact = _byExactAlias[nameKey];
    if (exact != null) return exact;
    for (final (alias, rule) in _sortedAliases) {
      if (_aliasRegexByTerm[alias]!.hasMatch(nameKey)) {
        if (rule.isHdl && _isExcludedHdlName(nameKey)) continue;
        return rule;
      }
    }
    return null;
  }

  static ClinicalPolarity polarityFor({String? code, String? name}) =>
      lookup(code: code, name: name)?.polarity ?? ClinicalPolarity.both;

  /// Critical bounds apply only to a test identified by its LOINC code. A
  /// name can cover a different analyte, as in "Ionized Calcium".
  static CriticalBounds? criticalBoundsFor(String? code) =>
      _byCode[code?.trim().toLowerCase() ?? '']?.criticalBounds;

  static bool isUnitlessAllowed({String? code, String? name}) =>
      lookup(code: code, name: name)?.allowsUnitless ?? false;

  static bool isHdl({String? code, String? name}) =>
      lookup(code: code, name: name)?.isHdl ?? false;

  static bool isGlucose({String? code, String? name}) =>
      lookup(code: code, name: name)?.primaryCode == '2345-7';

  /// Whether two units mean the same for this test. "1" and "Ratio" are one
  /// unit only for a test measured as a ratio.
  static bool areSameUnit(String a, String b, {String? code, String? name}) {
    final left = UnitParser.canonicalize(a, allowDimensionlessOne: true);
    final right = UnitParser.canonicalize(b, allowDimensionlessOne: true);
    return left == right &&
        _isSameUnit(a.trim(), b.trim(), left, lookup(code: code, name: name));
  }

  static bool _isSameUnit(
    String a,
    String b,
    String canonical,
    ClinicalMetricRule? rule,
  ) =>
      canonical != 'Ratio' ||
      a.toLowerCase() == b.toLowerCase() ||
      (rule != null &&
          (rule.canonicalUnit == 'Ratio' ||
              rule.toCanonicalConverters.containsKey('Ratio')));

  static bool _isBloodOrUnknown(Specimen specimen) =>
      specimen == Specimen.blood || specimen == Specimen.unknown;

  static String _nameKey(String? name) => (name ?? '')
      .trim()
      .toLowerCase()
      .replaceAll(RegExp('[\u2010-\u2015]'), '-');

  static final RegExp _hdlExclusionRegex = RegExp(
    r'\bnon[- ]?hdl|\bratio\b|\w\s*/\s*hdl\b|\w:hdl\b|\bhdl\w*\s*/|\bhdl:\w',
  );

  static bool _isExcludedHdlName(String nameKey) =>
      _hdlExclusionRegex.hasMatch(nameKey);

  static ClinicalConversion toCanonical({
    required double value,
    required String unit,
    String? code,
    String? name,
  }) {
    final rule = lookup(code: code, name: name);
    if (rule == null || rule.canonicalUnit.isEmpty) {
      return (value: value, compatible: false);
    }
    final trimmed = unit.trim();
    if (trimmed.isEmpty) {
      return rule.allowsUnitless
          ? (value: value, compatible: true)
          : (value: value, compatible: false);
    }
    final canon = UnitParser.canonicalize(trimmed, allowDimensionlessOne: true);
    final fn = rule.toCanonicalConverters[canon];
    if (fn != null) {
      return (value: fn(value), compatible: true);
    }
    final viaUcum = const UcumConverter().convert(
      value,
      from: canon,
      to: rule.canonicalUnit,
      molarMassGPerMol: rule.molarMassGPerMol,
    );
    if (viaUcum is Success<double>) {
      return (value: viaUcum.value, compatible: true);
    }
    return (value: value, compatible: false);
  }

  static ClinicalConversion fromCanonical({
    required double value,
    required String targetUnit,
    String? code,
    String? name,
  }) {
    final rule = lookup(code: code, name: name);
    if (rule == null || rule.canonicalUnit.isEmpty) {
      return (value: value, compatible: false);
    }
    final trimmed = targetUnit.trim();
    if (trimmed.isEmpty) {
      return rule.allowsUnitless
          ? (value: value, compatible: true)
          : (value: value, compatible: false);
    }
    final canon = UnitParser.canonicalize(trimmed, allowDimensionlessOne: true);
    final fn = rule.fromCanonicalConverters[canon];
    if (fn != null) {
      return (value: fn(value), compatible: true);
    }
    final viaUcum = const UcumConverter().convert(
      value,
      from: rule.canonicalUnit,
      to: canon,
      molarMassGPerMol: rule.molarMassGPerMol,
    );
    if (viaUcum is Success<double>) {
      return (value: viaUcum.value, compatible: true);
    }
    return (value: value, compatible: false);
  }

  static ClinicalConversion convertValue({
    required double value,
    required String fromUnit,
    required String toUnit,
    String? code,
    String? name,
  }) {
    final rule = lookup(code: code, name: name);
    final allowUnitless = rule?.allowsUnitless ?? false;
    final fromTrim = fromUnit.trim();
    final toTrim = toUnit.trim();
    if (fromTrim.isEmpty || toTrim.isEmpty) {
      if (allowUnitless) {
        if (fromTrim.isEmpty && toTrim.isEmpty) {
          return (value: value, compatible: true);
        }
        final nonEmpty = fromTrim.isEmpty ? toTrim : fromTrim;
        final otherCanon = UnitParser.canonicalize(
          nonEmpty,
          allowDimensionlessOne: true,
        );
        if (rule != null &&
            (otherCanon == rule.canonicalUnit ||
                rule.toCanonicalConverters.containsKey(otherCanon))) {
          return fromTrim.isEmpty
              ? fromCanonical(
                  value: value,
                  targetUnit: nonEmpty,
                  code: code,
                  name: name,
                )
              : toCanonical(
                  value: value,
                  unit: nonEmpty,
                  code: code,
                  name: name,
                );
        }
      }
      return (value: value, compatible: false);
    }

    final fromCanon = UnitParser.canonicalize(
      fromTrim,
      allowDimensionlessOne: true,
    );
    final toCanon = UnitParser.canonicalize(
      toTrim,
      allowDimensionlessOne: true,
    );
    if (fromCanon == toCanon) {
      return (
        value: value,
        compatible: _isSameUnit(fromTrim, toTrim, fromCanon, rule),
      );
    }

    if (rule != null && rule.canonicalUnit.isNotEmpty) {
      final toC = rule.toCanonicalConverters[fromCanon];
      if (toC != null) {
        final canonVal = toC(value);
        if (toCanon == rule.canonicalUnit) {
          return (value: canonVal, compatible: true);
        }
        final fromC = rule.fromCanonicalConverters[toCanon];
        if (fromC != null) {
          return (value: fromC(canonVal), compatible: true);
        }
        final tailUcum = const UcumConverter().convert(
          canonVal,
          from: rule.canonicalUnit,
          to: toCanon,
          molarMassGPerMol: rule.molarMassGPerMol,
        );
        if (tailUcum is Success<double>) {
          return (value: tailUcum.value, compatible: true);
        }
      }
    }

    final ucum = const UcumConverter().convert(
      value,
      from: fromCanon,
      to: toCanon,
      molarMassGPerMol: rule?.molarMassGPerMol,
    );
    if (ucum is Success<double>) {
      return (value: ucum.value, compatible: true);
    }
    return (value: value, compatible: false);
  }
}
