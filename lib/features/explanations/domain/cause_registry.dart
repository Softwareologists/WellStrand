import 'package:phr/features/explanations/domain/lab_test_knowledge.dart';
import 'package:phr/features/explanations/domain/nlg_schema.dart';

class CauseSpec {
  const CauseSpec({required this.causeId, required this.priority});

  final CauseId causeId;
  final int priority;
}

const Map<CauseId, CauseSpec> causeRegistry = {
  CauseId.cardiacMarkers: CauseSpec(
    causeId: CauseId.cardiacMarkers,
    priority: 0,
  ),
  CauseId.renalFiltration: CauseSpec(
    causeId: CauseId.renalFiltration,
    priority: 1,
  ),
  CauseId.electrolyteFluid: CauseSpec(
    causeId: CauseId.electrolyteFluid,
    priority: 2,
  ),
  CauseId.hematologicCells: CauseSpec(
    causeId: CauseId.hematologicCells,
    priority: 3,
  ),
  CauseId.glycemicControl: CauseSpec(
    causeId: CauseId.glycemicControl,
    priority: 4,
  ),
  CauseId.hepaticFunction: CauseSpec(
    causeId: CauseId.hepaticFunction,
    priority: 5,
  ),
  CauseId.lipidMetabolism: CauseSpec(
    causeId: CauseId.lipidMetabolism,
    priority: 6,
  ),
  CauseId.thyroidRegulation: CauseSpec(
    causeId: CauseId.thyroidRegulation,
    priority: 7,
  ),
  CauseId.urinaryFindings: CauseSpec(
    causeId: CauseId.urinaryFindings,
    priority: 8,
  ),
  CauseId.coagulation: CauseSpec(causeId: CauseId.coagulation, priority: 9),
  CauseId.inflammationMarkers: CauseSpec(
    causeId: CauseId.inflammationMarkers,
    priority: 10,
  ),
  CauseId.ironStudies: CauseSpec(causeId: CauseId.ironStudies, priority: 11),
  CauseId.vitaminsNutrients: CauseSpec(
    causeId: CauseId.vitaminsNutrients,
    priority: 12,
  ),
  CauseId.pancreaticEnzymes: CauseSpec(
    causeId: CauseId.pancreaticEnzymes,
    priority: 13,
  ),
  CauseId.uricAcid: CauseSpec(causeId: CauseId.uricAcid, priority: 14),
  CauseId.metabolicMarkers: CauseSpec(
    causeId: CauseId.metabolicMarkers,
    priority: 15,
  ),
  CauseId.otherClinical: CauseSpec(
    causeId: CauseId.otherClinical,
    priority: 99,
  ),
};

const Map<String, CauseId> medlinePlusPageCauseMap = {
  'creatinine-test': CauseId.renalFiltration,
  'estimated-glomerular-filtration-rate-egfr-and-gfr-tests':
      CauseId.renalFiltration,
  'bun-blood-urea-nitrogen': CauseId.renalFiltration,
  'microalbumin-creatinine-ratio': CauseId.renalFiltration,
  'electrolyte-panel': CauseId.electrolyteFluid,
  'chloride-blood-test': CauseId.electrolyteFluid,
  'carbon-dioxide-co2-in-blood': CauseId.electrolyteFluid,
  'anion-gap-blood-test': CauseId.electrolyteFluid,
  'calcium-blood-test': CauseId.electrolyteFluid,
  'magnesium-blood-test': CauseId.electrolyteFluid,
  'phosphate-in-blood-test': CauseId.electrolyteFluid,
  'osmolality-tests': CauseId.electrolyteFluid,
  'alt-blood-test': CauseId.hepaticFunction,
  'ast-test': CauseId.hepaticFunction,
  'alkaline-phosphatase': CauseId.hepaticFunction,
  'bilirubin-blood-test': CauseId.hepaticFunction,
  'gamma-glutamyl-transferase-ggt-test': CauseId.hepaticFunction,
  'liver-function-tests': CauseId.hepaticFunction,
  'albumin-blood-test': CauseId.hepaticFunction,
  'total-protein-and-albumin-globulin-a-g-ratio': CauseId.hepaticFunction,
  'ammonia-levels': CauseId.hepaticFunction,
  'blood-glucose-test': CauseId.glycemicControl,
  'hemoglobin-a1c-hba1c-test': CauseId.glycemicControl,
  'cholesterol-levels': CauseId.lipidMetabolism,
  'triglycerides-test': CauseId.lipidMetabolism,
  'complete-blood-count-cbc': CauseId.hematologicCells,
  'hemoglobin-test': CauseId.hematologicCells,
  'hematocrit-test': CauseId.hematologicCells,
  'white-blood-count-wbc': CauseId.hematologicCells,
  'blood-differential': CauseId.hematologicCells,
  'platelet-tests': CauseId.hematologicCells,
  'mpv-blood-test': CauseId.hematologicCells,
  'red-blood-cell-rbc-count': CauseId.hematologicCells,
  'red-blood-cell-rbc-indices': CauseId.hematologicCells,
  'mcv-mean-corpuscular-volume': CauseId.hematologicCells,
  'rdw-red-cell-distribution-width': CauseId.hematologicCells,
  'blood-smear': CauseId.hematologicCells,
  'tsh-thyroid-stimulating-hormone-test': CauseId.thyroidRegulation,
  'thyroxine-t4-test': CauseId.thyroidRegulation,
  'triiodothyronine-t3-tests': CauseId.thyroidRegulation,
  'thyroid-antibody-tests': CauseId.thyroidRegulation,
  'glucose-in-urine-test': CauseId.urinaryFindings,
  'ketones-in-urine': CauseId.urinaryFindings,
  'protein-in-urine': CauseId.urinaryFindings,
  'blood-in-urine': CauseId.urinaryFindings,
  'nitrites-in-urine': CauseId.urinaryFindings,
  'bilirubin-in-urine': CauseId.urinaryFindings,
  'epithelial-cells-in-urine': CauseId.urinaryFindings,
  'mucus-in-urine': CauseId.urinaryFindings,
  'urobilinogen-in-urine': CauseId.urinaryFindings,
  'c-reactive-protein-crp-test': CauseId.inflammationMarkers,
  'erythrocyte-sedimentation-rate-esr': CauseId.inflammationMarkers,
  'prothrombin-time-test-and-inr-ptinr': CauseId.coagulation,
  'coagulation-factor-tests': CauseId.coagulation,
  'd-dimer-test': CauseId.coagulation,
  'procalcitonin-test': CauseId.inflammationMarkers,
  'globulin-test': CauseId.hepaticFunction,
  'ferritin-blood-test': CauseId.ironStudies,
  'iron-tests': CauseId.ironStudies,
  'vitamin-d-test': CauseId.vitaminsNutrients,
  'vitamin-b-test': CauseId.vitaminsNutrients,
  'troponin-test': CauseId.cardiacMarkers,
  'natriuretic-peptide-tests-bnp-nt-probnp': CauseId.cardiacMarkers,
  'uric-acid-test': CauseId.uricAcid,
  'lactate-test': CauseId.metabolicMarkers,
  'lipase-tests': CauseId.pancreaticEnzymes,
  'amylase-test': CauseId.pancreaticEnzymes,
  'creatine-kinase-test': CauseId.otherClinical,
  'hepatitis-testing': CauseId.hepaticFunction,
};

const Map<String, String> loincPageAliases = {
  '5794-3': 'blood-in-urine',
  '5804-0': 'protein-in-urine',
  '98979-8': 'estimated-glomerular-filtration-rate-egfr-and-gfr-tests',
};

const Map<String, List<CauseId>> loincCauseMap = {
  '2160-0': [CauseId.renalFiltration],
  '38483-4': [CauseId.renalFiltration],
  '33914-3': [CauseId.renalFiltration],
  '98979-8': [CauseId.renalFiltration],
  '62238-1': [CauseId.renalFiltration],
  '48643-1': [CauseId.renalFiltration],
  '48642-3': [CauseId.renalFiltration],
  '3094-0': [CauseId.renalFiltration],
  '2823-3': [CauseId.electrolyteFluid, CauseId.renalFiltration],
  '6298-4': [CauseId.electrolyteFluid, CauseId.renalFiltration],
  '2951-2': [CauseId.electrolyteFluid, CauseId.renalFiltration],
  '2947-0': [CauseId.electrolyteFluid, CauseId.renalFiltration],
  '2075-0': [CauseId.electrolyteFluid],
  '2028-9': [CauseId.electrolyteFluid],
  '17861-6': [CauseId.electrolyteFluid],
  '19123-9': [CauseId.electrolyteFluid],
  '1742-6': [CauseId.hepaticFunction],
  '1743-4': [CauseId.hepaticFunction],
  '1744-2': [CauseId.hepaticFunction],
  '1920-8': [CauseId.hepaticFunction],
  '30239-8': [CauseId.hepaticFunction],
  '6768-6': [CauseId.hepaticFunction],
  '1975-2': [CauseId.hepaticFunction],
  '1968-7': [CauseId.hepaticFunction],
  '2345-7': [CauseId.glycemicControl],
  '2339-0': [CauseId.glycemicControl],
  '1558-6': [CauseId.glycemicControl],
  '41653-7': [CauseId.glycemicControl],
  '4548-4': [CauseId.glycemicControl],
  '17856-6': [CauseId.glycemicControl],
  '2093-3': [CauseId.lipidMetabolism],
  '13457-7': [CauseId.lipidMetabolism],
  '2089-1': [CauseId.lipidMetabolism],
  '2085-9': [CauseId.lipidMetabolism],
  '2571-8': [CauseId.lipidMetabolism],
  '43396-1': [CauseId.lipidMetabolism],
  '9830-1': [CauseId.lipidMetabolism],
  '718-7': [CauseId.hematologicCells],
  '20509-6': [CauseId.hematologicCells],
  '6690-2': [CauseId.hematologicCells],
  '26464-8': [CauseId.hematologicCells],
  '777-3': [CauseId.hematologicCells],
  '26515-7': [CauseId.hematologicCells],
  '4544-3': [CauseId.hematologicCells],
  '789-8': [CauseId.hematologicCells],
  '3016-3': [CauseId.thyroidRegulation],
  '3024-7': [CauseId.thyroidRegulation],
  '3051-0': [CauseId.thyroidRegulation],
  '5792-7': [CauseId.urinaryFindings, CauseId.glycemicControl],
  '5797-6': [CauseId.urinaryFindings, CauseId.glycemicControl],
  '5804-0': [CauseId.urinaryFindings, CauseId.renalFiltration],
  '5794-3': [CauseId.urinaryFindings],
  '5802-4': [CauseId.urinaryFindings],
  '6301-6': [CauseId.coagulation],
  '34714-6': [CauseId.coagulation],
  '1988-5': [CauseId.inflammationMarkers],
  '30522-7': [CauseId.inflammationMarkers],
  '4537-7': [CauseId.inflammationMarkers],
  '2276-4': [CauseId.ironStudies],
  '2498-4': [CauseId.ironStudies],
  '1989-3': [CauseId.vitaminsNutrients],
  '2132-9': [CauseId.vitaminsNutrients],
  '10839-9': [CauseId.cardiacMarkers],
  '30934-4': [CauseId.cardiacMarkers],
  '3040-3': [CauseId.pancreaticEnzymes],
  '1798-8': [CauseId.pancreaticEnzymes],
  '3084-1': [CauseId.uricAcid],
  '2524-7': [CauseId.metabolicMarkers],
  '32693-4': [CauseId.metabolicMarkers],
};

const Map<(String, CauseId), Set<Direction>> _secondaryCauseAllowedDirections =
    {
      ('5792-7', CauseId.glycemicControl): {Direction.high, Direction.abnormal},
      ('5797-6', CauseId.glycemicControl): {Direction.high, Direction.abnormal},
      ('5804-0', CauseId.renalFiltration): {Direction.high, Direction.abnormal},
      ('2823-3', CauseId.renalFiltration): {Direction.high},
      ('6298-4', CauseId.renalFiltration): {Direction.high},
      ('2951-2', CauseId.renalFiltration): {Direction.high, Direction.low},
      ('2947-0', CauseId.renalFiltration): {Direction.high, Direction.low},
    };

const Map<String, CbcLineage> _cbcLineageByCode = {
  '718-7': CbcLineage.rbc,
  '20509-6': CbcLineage.rbc,
  '4544-3': CbcLineage.rbc,
  '789-8': CbcLineage.rbc,
  '787-2': CbcLineage.rbc,
  '785-6': CbcLineage.rbc,
  '786-4': CbcLineage.rbc,
  '788-0': CbcLineage.rbc,
  '6690-2': CbcLineage.wbc,
  '26464-8': CbcLineage.wbc,
  '751-8': CbcLineage.wbc,
  '770-8': CbcLineage.wbc,
  '731-0': CbcLineage.wbc,
  '736-9': CbcLineage.wbc,
  '742-7': CbcLineage.wbc,
  '5905-5': CbcLineage.wbc,
  '711-2': CbcLineage.wbc,
  '713-8': CbcLineage.wbc,
  '704-7': CbcLineage.wbc,
  '706-2': CbcLineage.wbc,
  '777-3': CbcLineage.platelet,
  '26515-7': CbcLineage.platelet,
  '32623-1': CbcLineage.platelet,
};

const Map<String, String> _vitaminSubgroupByCode = {
  '1989-3': 'vitamin_d',
  '2132-9': 'vitamin_b12',
};

const Set<String> _urineGlycemicCodes = {'5792-7', '5797-6'};
const Set<String> _urineGlycemicNames = {'urine glucose', 'urine ketones'};

const Map<String, List<CauseId>> nameCauseFallbacks = {
  'creatinine': [CauseId.renalFiltration],
  'egfr': [CauseId.renalFiltration],
  'bun': [CauseId.renalFiltration],
  'potassium': [CauseId.electrolyteFluid, CauseId.renalFiltration],
  'sodium': [CauseId.electrolyteFluid, CauseId.renalFiltration],
  'alt': [CauseId.hepaticFunction],
  'ast': [CauseId.hepaticFunction],
  'alp': [CauseId.hepaticFunction],
  'alkaline phosphatase': [CauseId.hepaticFunction],
  'total bilirubin': [CauseId.hepaticFunction],
  'direct bilirubin': [CauseId.hepaticFunction],
  'fasting glucose': [CauseId.glycemicControl],
  'glucose': [CauseId.glycemicControl],
  'hemoglobin a1c': [CauseId.glycemicControl],
  'hba1c': [CauseId.glycemicControl],
  'total cholesterol': [CauseId.lipidMetabolism],
  'ldl cholesterol': [CauseId.lipidMetabolism],
  'hdl cholesterol': [CauseId.lipidMetabolism],
  'triglycerides': [CauseId.lipidMetabolism],
  'hemoglobin': [CauseId.hematologicCells],
  'white blood cell count': [CauseId.hematologicCells],
  'wbc': [CauseId.hematologicCells],
  'platelet count': [CauseId.hematologicCells],
  'platelets': [CauseId.hematologicCells],
  'tsh': [CauseId.thyroidRegulation],
  'free t4': [CauseId.thyroidRegulation],
  'urine glucose': [CauseId.urinaryFindings, CauseId.glycemicControl],
  'urine ketones': [CauseId.urinaryFindings, CauseId.glycemicControl],
  'urine protein': [CauseId.urinaryFindings, CauseId.renalFiltration],
  'urine blood': [CauseId.urinaryFindings],
  'urine nitrite': [CauseId.urinaryFindings],
};

const Map<String, CauseId> panelCauseFallback = {
  'Kidney Function': CauseId.renalFiltration,
  'Liver Function': CauseId.hepaticFunction,
  'Blood Sugar & Metabolic': CauseId.glycemicControl,
  'Lipid Profile': CauseId.lipidMetabolism,
  'Complete Blood Count': CauseId.hematologicCells,
  'Thyroid Panel': CauseId.thyroidRegulation,
  'Urine Analysis': CauseId.urinaryFindings,
};

CbcLineage resolveCbcLineage(String canonicalCode, String testName) {
  final byCode = _cbcLineageByCode[canonicalCode];
  if (byCode != null) return byCode;
  final n = testName.trim().toLowerCase();
  if (const [
    'hemoglobin',
    'hematocrit',
    'red blood',
    'rbc',
    'mcv',
    'mch',
    'rdw',
  ].any(n.contains)) {
    return CbcLineage.rbc;
  }
  if (const [
    'white blood',
    'wbc',
    'neutrophil',
    'lymphocyte',
    'monocyte',
    'eosinophil',
    'basophil',
  ].any(n.contains)) {
    return CbcLineage.wbc;
  }
  if (const ['platelet', 'mpv'].any(n.contains)) {
    return CbcLineage.platelet;
  }
  return CbcLineage.none;
}

/// Pure-Dart index over bundled MedlinePlus LOINC-to-page mappings.
class MedlinePlusIndex {
  const MedlinePlusIndex([this.loincToPage = const {}]);

  const MedlinePlusIndex.empty() : loincToPage = const {};

  factory MedlinePlusIndex.fromRepository(LabTestKnowledgeRepository repo) =>
      MedlinePlusIndex(repo.loincToPageMap);

  final Map<String, String> loincToPage;

  String? pageIdFor(String loincCode) =>
      loincToPage[loincCode] ?? loincPageAliases[loincCode];

  CauseId? causeForPage(String? pageId) =>
      pageId == null ? null : medlinePlusPageCauseMap[pageId];

  CauseId? _curatedPrimaryCause(String loincCode) {
    final mapped = loincCauseMap[loincCode];
    if (mapped != null) return mapped.first;
    return causeForPage(pageIdFor(loincCode));
  }

  bool areCorrelated(String codeA, String codeB) {
    if (codeA.isEmpty || codeB.isEmpty || codeA == codeB) return false;
    final causeA = _curatedPrimaryCause(codeA);
    final causeB = _curatedPrimaryCause(codeB);
    if (causeA != null && causeB != null) {
      if (causeA != causeB || causeA == CauseId.otherClinical) return false;
      if (causeA == CauseId.hematologicCells) {
        final linA = _cbcLineageByCode[codeA] ?? CbcLineage.none;
        final linB = _cbcLineageByCode[codeB] ?? CbcLineage.none;
        if (linA == CbcLineage.none ||
            linB == CbcLineage.none ||
            linA != linB) {
          return false;
        }
      }
      if (causeA == CauseId.vitaminsNutrients) {
        final vitA = _vitaminSubgroupByCode[codeA];
        final vitB = _vitaminSubgroupByCode[codeB];
        if (vitA != null && vitB != null && vitA != vitB) return false;
      }
      return true;
    }
    final pidA = pageIdFor(codeA);
    final pidB = pageIdFor(codeB);
    if (pidA != null && pidB != null && pidA == pidB) {
      if (pidA == 'complete-blood-count-cbc') {
        final linA = _cbcLineageByCode[codeA] ?? CbcLineage.none;
        final linB = _cbcLineageByCode[codeB] ?? CbcLineage.none;
        return linA != CbcLineage.none && linA == linB;
      }
      return true;
    }
    return false;
  }
}

bool isSecondaryCauseCompatible(
  String canonicalCode,
  CauseId secondaryCause,
  Direction? direction, {
  String testName = '',
}) {
  if (direction == null) return true;
  final allowed =
      _secondaryCauseAllowedDirections[(canonicalCode, secondaryCause)];
  if (allowed != null) return allowed.contains(direction);
  final nameL = testName.trim().toLowerCase();
  if (secondaryCause == CauseId.glycemicControl &&
      _urineGlycemicNames.contains(nameL)) {
    return direction == Direction.high || direction == Direction.abnormal;
  }
  if (secondaryCause == CauseId.renalFiltration && nameL == 'urine protein') {
    return direction == Direction.high || direction == Direction.abnormal;
  }
  if (secondaryCause == CauseId.renalFiltration && nameL == 'potassium') {
    return direction == Direction.high;
  }
  return true;
}

bool isUrineGlycemicObservation(NormalizedObservation obs) =>
    _urineGlycemicCodes.contains(obs.canonicalCode) ||
    _urineGlycemicNames.contains(obs.name.trim().toLowerCase());

bool isUrineKetonesObservation(NormalizedObservation obs) =>
    obs.canonicalCode == '5797-6' ||
    obs.name.trim().toLowerCase() == 'urine ketones';

bool isTraceOrMildKetones(NormalizedObservation obs) {
  if (!isUrineKetonesObservation(obs)) return false;
  final v = obs.value.trim().toLowerCase();
  return v == 'trace' || v == 'small' || v == '1+' || v == 'mild';
}

List<CauseId> resolveCandidateCauses(
  String canonicalCode,
  String testName,
  String panel, {
  Direction? direction,
  MedlinePlusIndex mpIndex = const MedlinePlusIndex.empty(),
}) {
  List<CauseId> gate(List<CauseId> causes) {
    if (direction == null || causes.length <= 1) return causes;
    final primary = causes.first;
    final filtered = [
      for (final cid in causes.skip(1))
        if (isSecondaryCauseCompatible(
          canonicalCode,
          cid,
          direction,
          testName: testName,
        ))
          cid,
    ];
    return [primary, ...filtered];
  }

  if (canonicalCode.isNotEmpty) {
    final mapped = loincCauseMap[canonicalCode];
    if (mapped != null) return gate(mapped);
    final pageCause = mpIndex.causeForPage(mpIndex.pageIdFor(canonicalCode));
    if (pageCause != null) return [pageCause];
  }

  final nameL = testName.trim().toLowerCase();
  final byName = nameCauseFallbacks[nameL];
  if (byName != null) return gate(byName);

  final byPanel = panelCauseFallback[panel];
  if (byPanel != null) return [byPanel];

  return const [CauseId.otherClinical];
}
