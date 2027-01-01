import 'package:phr/core/normalization/loinc_int8_index.dart';
import 'package:phr/core/normalization/metric_resolver.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/core/normalization/unit_parser.dart';

/// Deterministic Stage 3a alias fast path with specimen and unit-family
/// disambiguation matching `tool/ml/hybrid/loinc_hybrid.py`.
abstract final class LoincAliasFastPath {
  static const Map<String, (String pctCode, String absCode)> _wbcDiffCodes = {
    'neutrophil': ('770-8', '751-8'),
    'neutrophils': ('770-8', '751-8'),
    'lymphocyte': ('736-9', '731-0'),
    'lymphocytes': ('736-9', '731-0'),
    'monocyte': ('5905-5', '742-7'),
    'monocytes': ('5905-5', '742-7'),
    'eosinophil': ('713-8', '711-2'),
    'eosinophils': ('713-8', '711-2'),
    'basophil': ('706-2', '704-7'),
    'basophils': ('706-2', '704-7'),
  };

  static const Map<String, String> _urineExactAliases = {
    'glucose': '25428-4',
    'urine glucose': '25428-4',
    'sugar': '25428-4',
    'protein': '2888-6',
    'urine protein': '2888-6',
    'ketone': '2514-8',
    'ketones': '2514-8',
    'urine ketones': '2514-8',
    'urine ketones random': '2514-8',
    'ph': '5803-2',
    'urine ph': '5803-2',
    'specific gravity': '5811-5',
    'sp gravity': '5811-5',
    'urobilinogen': '5818-0',
    'bilirubin': '5770-3',
    'nitrite': '5802-4',
    'nitrites': '5802-4',
    'leukocyte esterase': '5799-2',
    'leucocyte esterase': '5799-2',
    'blood': '5794-3',
    'color': '5778-6',
    'colour': '5778-6',
    'appearance': '5767-9',
    'transparency': '5767-9',
    'clarity': '5767-9',
    'pus cells': '5821-4',
    'pus cell wbcs': '5821-4',
    'epithelial cells': '5787-7',
    'rbc': '5808-1',
    'red blood cells': '5808-1',
    'casts': '5772-9',
    'crystals': '5782-8',
  };

  static const Map<String, String> _bloodCoreAliases = {
    'hemoglobin': '718-7',
    'hemoglobin hb': '718-7',
    'hb': '718-7',
    'hgb': '718-7',
    'red blood cell count': '789-8',
    'red blood cell rbc count': '789-8',
    'rbc count': '789-8',
    'total rbc': '789-8',
    'hematocrit': '4544-3',
    'hematocrit pcv': '4544-3',
    'hematocrit hct': '4544-3',
    'pcv': '4544-3',
    'hct': '4544-3',
    'packed cell volume': '4544-3',
    'mean corpuscular volume': '787-2',
    'mean corpuscular volume mcv': '787-2',
    'mcv': '787-2',
    'mean corpuscular hemoglobin': '785-6',
    'mean corpuscular hemoglobin mch': '785-6',
    'mch': '785-6',
    'mean corpuscular hemoglobin concentration': '786-4',
    'mean corpuscular hemoglobin concentration mchc': '786-4',
    'mchc': '786-4',
    'mean corp hemo conc mchc': '786-4',
    'red cell distribution width': '788-0',
    'red cell distribution width rdw': '788-0',
    'red cell distribution width rdw cv': '788-0',
    'rdw': '788-0',
    'rdw cv': '788-0',
    'rdw sd': '21000-5',
    'red cell distribution width sd rdw sd': '21000-5',
    'mean platelet volume': '32623-1',
    'mean platelet volume mpv': '32623-1',
    'mpv': '32623-1',
    'white blood cell count': '6690-2',
    'white blood cell wbc count': '6690-2',
    'total leucocyte count': '6690-2',
    'total leukocyte count': '6690-2',
    'total leucocyte count tlc': '6690-2',
    'total leukocyte count tlc': '6690-2',
    'total leucocyte count wbc': '6690-2',
    'total leukocyte count wbc': '6690-2',
    'wbc': '6690-2',
    'wbc count': '6690-2',
    'tlc': '6690-2',
    'corrected tlc': '6690-2',
    'platelet count': '777-3',
    'platelets': '777-3',
    'plt': '777-3',
    'erythrocyte sedimentation rate': '4537-7',
    'erythrocyte sedimentation rate esr': '4537-7',
    'esr': '4537-7',
    'hba1c': '4548-4',
    'hemoglobin a1c': '4548-4',
    'glycosylated hemoglobin': '4548-4',
    'fasting blood sugar': '2345-7',
    'fasting blood sugar glucose': '2345-7',
    'fbs fasting blood sugar glucose': '2345-7',
    'glucose fasting': '2345-7',
    'fasting glucose': '2345-7',
    'fbs': '2345-7',
    'glucose': '2345-7',
    'average blood glucose': '27353-2',
    'average blood glucose abg': '27353-2',
    'estimated average glucose': '27353-2',
    'total cholesterol': '2093-3',
    'cholesterol total': '2093-3',
    'triglycerides': '2571-8',
    'triglyceride': '2571-8',
    'hdl cholesterol': '2085-9',
    'hdl cholesterol direct': '2085-9',
    'cholesterol hdl': '2085-9',
    'ldl cholesterol': '13457-7',
    'ldl cholesterol direct': '13457-7',
    'cholesterol ldl': '13457-7',
    'vldl cholesterol': '13458-5',
    'very low density lipoprotein': '13458-5',
    'non hdl cholesterol': '43396-1',
    'total bilirubin': '1975-2',
    'bilirubin total': '1975-2',
    'direct bilirubin': '1968-7',
    'bilirubin direct': '1968-7',
    'bilirubin conjugated direct': '1968-7',
    'indirect bilirubin': '1971-1',
    'bilirubin indirect': '1971-1',
    'aspartate aminotransferase ast sgot': '1920-8',
    'aspartate aminotransferase': '1920-8',
    'ast sgot': '1920-8',
    'sgot': '1920-8',
    'ast': '1920-8',
    'alanine aminotransferase alt sgpt': '1742-6',
    'alanine transaminase sgpt': '1742-6',
    'alanine aminotransferase': '1742-6',
    'alt sgpt': '1742-6',
    'sgpt': '1742-6',
    'alt': '1742-6',
    'alkaline phosphatase': '6768-6',
    'alp': '6768-6',
    'gamma glutamyl transferase': '2324-2',
    'ggt': '2324-2',
    'total protein': '2885-2',
    'protein total': '2885-2',
    'albumin': '1751-7',
    'albumin serum': '1751-7',
    'globulin': '10834-0',
    'serum globulin': '10834-0',
    'albumin globulin ratio': '1759-0',
    'serum alb globulin ratio': '1759-0',
    'a g ratio': '1759-0',
    'lactate dehydrogenase': '2532-0',
    'ldh': '2532-0',
    'blood urea nitrogen': '3094-0',
    'blood urea nitrogen bun': '3094-0',
    'bun': '3094-0',
    'urea': '3091-6',
    'urea calculated': '3091-6',
    'creatinine': '2160-0',
    'creatinine serum': '2160-0',
    'serum creatinine': '2160-0',
    'uric acid': '3084-1',
    'egfr': '33914-3',
    'egfr estimated glomerular filtration rate': '33914-3',
    'est glomerular filtration rate egfr': '33914-3',
    'estimated glomerular filtration rate': '33914-3',
    'sodium': '2951-2',
    'sodium serum': '2951-2',
    'sodium na': '2951-2',
    'potassium': '2823-3',
    'potassium serum': '2823-3',
    'potassium k': '2823-3',
    'chloride': '2075-0',
    'chloride serum': '2075-0',
    'calcium': '17861-6',
    'calcium serum': '17861-6',
    'calcium total': '17861-6',
    'total calcium': '17861-6',
    'carbon dioxide total': '2028-9',
    'total co2': '2028-9',
    'co2': '2028-9',
    'magnesium': '19123-9',
    'inr': '6301-6',
    'pt inr': '6301-6',
    'prothrombin time inr': '6301-6',
    'troponin i': '10839-9',
    'phosphorus inorganic': '2777-1',
    'tsh': '3016-3',
    'tsh ultrasensitive': '3016-3',
    'thyroid stimulating hormone': '3016-3',
    'total thyroxine t4': '3026-2',
    'thyroxine t4': '3026-2',
    't4': '3026-2',
    'total triiodothyronine t3': '3053-6',
    'triiodothyronine t3': '3053-6',
    't3': '3053-6',
    'free thyroxine ft4': '3024-7',
    '25 hydroxyvitamin d': '1989-3',
    '25 oh vitamin d total': '1989-3',
    '25 oh vitamin d': '1989-3',
    'vitamin d total': '1989-3',
    'vitamin b12': '2132-9',
    'vitamin b 12': '2132-9',
    'high sensitivity crp': '30522-7',
    'high sensitivity c reactive protein hs crp': '30522-7',
    'hs crp': '30522-7',
    'c reactive protein': '1988-5',
    'total iron binding capacity': '2500-7',
    'total iron binding capacity tibc': '2500-7',
    'tibc': '2500-7',
    'unsat iron binding capacity uibc': '2501-5',
    'transferrin saturation': '2502-3',
    'iron': '2498-4',
    'ferritin': '2276-4',
  };

  static final RegExp _dottedAcronymRegex = RegExp(
    r'\b(?:[a-z]\.){2,}[a-z]?\b',
  );
  static final RegExp _nonAlnumRegex = RegExp(r'[^a-z0-9]+');

  static String cleanKey(String name) {
    var s = name
        .trim()
        .toLowerCase()
        .replaceAll('haemoglobin', 'hemoglobin')
        .replaceAll('haematocrit', 'hematocrit')
        .replaceAll('leucocyte', 'leukocyte')
        .replaceAll('colour', 'color');
    s = s.replaceAllMapped(
      _dottedAcronymRegex,
      (m) => m.group(0)!.replaceAll('.', ''),
    );
    return s.replaceAll(_nonAlnumRegex, ' ').trim();
  }

  static bool isPercentUnit(String? unit) =>
      LoincInt8Index.normalizeUnitToken(unit ?? '') == '%';

  static bool isCountUnit(String? unit) =>
      unit != null && UnitParser.isCountUnit(unit);

  static String? resolve({
    required String label,
    String? unit,
    Specimen specimen = Specimen.unknown,
  }) {
    final code =
        _resolveKey(label, cleanKey(label), unit, specimen) ??
        _resolveKey(
          label,
          cleanKey(MetricResolver.cleanLabel(label, specimen)),
          unit,
          specimen,
        );
    return code == null || MetricResolver.contradictsWholeBlood(label, code)
        ? null
        : code;
  }

  static String? _resolveKey(
    String label,
    String key,
    String? unit,
    Specimen specimen,
  ) {
    if (key.isEmpty) return null;
    final normU = LoincInt8Index.normalizeUnitToken(unit ?? '');

    if (specimen == Specimen.urine ||
        normU == '/hpf' ||
        normU == '/lpf' ||
        key.startsWith('urine ')) {
      final exact = _urineExactAliases[key];
      if (exact != null) return exact;
      for (final entry in _urineExactAliases.entries) {
        if (entry.key.length >= 4 &&
            RegExp(r'\b' + RegExp.escape(entry.key) + r'\b').hasMatch(key)) {
          return entry.value;
        }
      }
    }

    final words = key.split(' ');
    final isAbsLabel = words.contains('absolute') || key.startsWith('abs ');
    for (final entry in _wbcDiffCodes.entries) {
      if (words.contains(entry.key)) {
        if (isPercentUnit(unit) && !isAbsLabel) return entry.value.$1;
        if (isCountUnit(unit) || isAbsLabel) return entry.value.$2;
      }
    }

    final isPressure = normU.startsWith('mm[hg') || normU == 'kpa';
    if (specimen != Specimen.urine && !isPressure) {
      final direct = _bloodCoreAliases[key];
      if (direct != null) return direct;
      final nqKey = cleanKey(LoincInt8Index.normalizeClinicalQuery(label));
      return _bloodCoreAliases[nqKey];
    }
    return null;
  }
}
