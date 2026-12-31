import 'package:phr/core/normalization/clinical_metadata.dart';
import 'package:phr/core/normalization/unit_parser.dart';

export 'package:phr/core/normalization/clinical_metadata.dart'
    show ClinicalConversion, ClinicalPolarity, CriticalBounds;
export 'package:phr/core/normalization/unit_parser.dart'
    show
        BoundKind,
        NumericBound,
        RangeKind,
        RangeUnitResult,
        RangeUnitStatus,
        RawParsedRange;

enum TriageTier { critical, actionable, nonActionableSide, normal, unknown }

enum CriticalSide { high, low }

typedef TriageDetail = ({TriageTier tier, CriticalSide? criticalSide});

class TriageInput {
  const TriageInput({
    required this.status,
    required this.value,
    this.unit = '',
    this.rangeText = '',
    this.canonicalCode = '',
    this.name = '',
  });

  final String status;
  final String value;
  final String unit;
  final String rangeText;
  final String canonicalCode;
  final String name;
}

bool _crossesLowStrict(double value, BoundKind boundKind, double limit) =>
    ((boundKind == BoundKind.exact || boundKind == BoundKind.lte) &&
        value < limit) ||
    (boundKind == BoundKind.lt && value <= limit);

bool _crossesHighStrict(double value, BoundKind boundKind, double limit) =>
    ((boundKind == BoundKind.exact || boundKind == BoundKind.gte) &&
        value > limit) ||
    (boundKind == BoundKind.gt && value >= limit);

ClinicalConversion _convertValueToRangeUnit(
  double v,
  String itemUnit,
  RangeUnitResult rangeUnitResult, {
  String code = '',
  String nameLower = '',
}) {
  if (rangeUnitResult.status == RangeUnitStatus.none) {
    return (value: v, compatible: true);
  }
  if (rangeUnitResult.status == RangeUnitStatus.unknown) {
    return (value: v, compatible: false);
  }
  final rangeUnit = rangeUnitResult.unit;
  final itemTrim = itemUnit.trim();
  if (itemTrim.isEmpty) {
    return ClinicalMetadataRegistry.isUnitlessAllowed(
          code: code,
          name: nameLower,
        )
        ? ClinicalMetadataRegistry.convertValue(
            value: v,
            fromUnit: '',
            toUnit: rangeUnit,
            code: code,
            name: nameLower,
          )
        : (value: v, compatible: true);
  }
  return ClinicalMetadataRegistry.convertValue(
    value: v,
    fromUnit: itemTrim,
    toUnit: rangeUnit,
    code: code,
    name: nameLower,
  );
}

CriticalSide? compareValueToRange(
  Object? value,
  String rangeText, {
  String unit = '',
  String code = '',
  String nameLower = '',
}) {
  final bound = UnitParser.parseNumericBound(value);
  var v = bound.value;
  final boundKind = bound.boundKind;
  final rng = rangeText.trim();
  if (v == null || rng.isEmpty) return null;
  final parsed = UnitParser.parseReferenceRangeRaw(rng);
  if (parsed.kind == RangeKind.none) return null;
  if (parsed.unitResult.status == RangeUnitStatus.unknown) return null;
  if (parsed.unitResult.status == RangeUnitStatus.known &&
      unit.trim().isNotEmpty) {
    final conv = _convertValueToRangeUnit(
      v,
      unit,
      parsed.unitResult,
      code: code,
      nameLower: nameLower,
    );
    if (!conv.compatible) return null;
    v = conv.value;
  }
  switch (parsed.kind) {
    case RangeKind.pair:
      if (parsed.low == null || parsed.high == null) return null;
      if (_crossesHighStrict(v, boundKind, parsed.high!)) {
        return CriticalSide.high;
      }
      if (_crossesLowStrict(v, boundKind, parsed.low!)) {
        return CriticalSide.low;
      }
      return null;
    case RangeKind.upper:
      if (parsed.high == null) return null;
      if (parsed.inclusive) {
        if (_crossesHighStrict(v, boundKind, parsed.high!)) {
          return CriticalSide.high;
        }
      } else if ((boundKind == BoundKind.exact ||
              boundKind == BoundKind.gt ||
              boundKind == BoundKind.gte) &&
          v >= parsed.high!) {
        return CriticalSide.high;
      }
      return null;
    case RangeKind.lower:
      if (parsed.low == null) return null;
      if (parsed.inclusive) {
        if (_crossesLowStrict(v, boundKind, parsed.low!)) {
          return CriticalSide.low;
        }
      } else if ((boundKind == BoundKind.exact ||
              boundKind == BoundKind.lt ||
              boundKind == BoundKind.lte) &&
          v <= parsed.low!) {
        return CriticalSide.low;
      }
      return null;
    case RangeKind.none:
      return null;
  }
}

bool? isValueInRange(
  Object? value,
  String rangeText, {
  String unit = '',
  String code = '',
  String nameLower = '',
}) {
  final bound = UnitParser.parseNumericBound(value);
  var v = bound.value;
  final boundKind = bound.boundKind;
  final rng = rangeText.trim();
  if (v == null || rng.isEmpty) return null;
  final parsed = UnitParser.parseReferenceRangeRaw(rng);
  if (parsed.kind == RangeKind.none) return null;
  if (parsed.unitResult.status == RangeUnitStatus.unknown) return null;
  if (parsed.unitResult.status == RangeUnitStatus.known &&
      unit.trim().isNotEmpty) {
    final conv = _convertValueToRangeUnit(
      v,
      unit,
      parsed.unitResult,
      code: code,
      nameLower: nameLower,
    );
    if (!conv.compatible) return null;
    v = conv.value;
  }
  final side = compareValueToRange(
    value,
    rng,
    unit: unit,
    code: code,
    nameLower: nameLower,
  );
  if (side != null) return false;
  switch (parsed.kind) {
    case RangeKind.pair:
      if (parsed.low == null || parsed.high == null) return null;
      if (boundKind == BoundKind.exact) {
        return parsed.low! <= v && v <= parsed.high!;
      }
      return null;
    case RangeKind.upper:
      if (parsed.high == null) return null;
      if (parsed.inclusive) {
        final isLeq =
            boundKind == BoundKind.exact ||
            boundKind == BoundKind.lt ||
            boundKind == BoundKind.lte;
        return isLeq && v <= parsed.high! ? true : null;
      }
      if ((boundKind == BoundKind.exact && v < parsed.high!) ||
          (boundKind == BoundKind.lt && v <= parsed.high!) ||
          (boundKind == BoundKind.lte && v < parsed.high!)) {
        return true;
      }
      return null;
    case RangeKind.lower:
      if (parsed.low == null) return null;
      if (parsed.inclusive) {
        final isGeq =
            boundKind == BoundKind.exact ||
            boundKind == BoundKind.gt ||
            boundKind == BoundKind.gte;
        return isGeq && v >= parsed.low! ? true : null;
      }
      if ((boundKind == BoundKind.exact && v > parsed.low!) ||
          (boundKind == BoundKind.gt && v >= parsed.low!) ||
          (boundKind == BoundKind.gte && v > parsed.low!)) {
        return true;
      }
      return null;
    case RangeKind.none:
      return null;
  }
}

TriageDetail classifyResultTriageDetail(TriageInput item) {
  var status = item.status.trim().toLowerCase();
  if (status == 'criticalhigh' || status == 'critical_high') {
    return (tier: TriageTier.critical, criticalSide: CriticalSide.high);
  }
  if (status == 'criticallow' || status == 'critical_low') {
    return (tier: TriageTier.critical, criticalSide: CriticalSide.low);
  }

  final code = item.canonicalCode.trim();
  final nameLower = item.name.trim().toLowerCase();
  final unitRaw = item.unit.trim();
  final rangeText = item.rangeText.trim();
  final bound = UnitParser.parseNumericBound(item.value);
  final rawValue = bound.value;
  final boundKind = bound.boundKind;
  final polarity = ClinicalMetadataRegistry.polarityFor(
    code: code,
    name: nameLower,
  );
  final bounds = ClinicalMetadataRegistry.criticalBoundsFor(
    code: code,
    name: nameLower,
  );

  if (status == 'normal') {
    if (rawValue != null) {
      // Fail safe: unparseable multi-band / age-sex ranges still trigger panic bounds.
      final shouldCheckCritical =
          rangeText.isEmpty ||
          isValueInRange(
                item.value,
                rangeText,
                unit: unitRaw,
                code: code,
                nameLower: nameLower,
              ) !=
              true;
      if (shouldCheckCritical && bounds != null) {
        final conv = ClinicalMetadataRegistry.toCanonical(
          value: rawValue,
          unit: unitRaw,
          code: code,
          name: nameLower,
        );
        if (conv.compatible) {
          if (bounds.low != null &&
              _crossesLowStrict(conv.value, boundKind, bounds.low!)) {
            return (tier: TriageTier.critical, criticalSide: CriticalSide.low);
          }
          if (bounds.high != null &&
              _crossesHighStrict(conv.value, boundKind, bounds.high!)) {
            return (tier: TriageTier.critical, criticalSide: CriticalSide.high);
          }
        }
      }
    }
    return (tier: TriageTier.normal, criticalSide: null);
  }

  if (status == 'critical') {
    if (rawValue != null) {
      if (bounds != null) {
        final conv = ClinicalMetadataRegistry.toCanonical(
          value: rawValue,
          unit: unitRaw,
          code: code,
          name: nameLower,
        );
        if (conv.compatible) {
          if (bounds.low != null &&
              (boundKind == BoundKind.exact ||
                  boundKind == BoundKind.lt ||
                  boundKind == BoundKind.lte) &&
              conv.value <= bounds.low!) {
            return (tier: TriageTier.critical, criticalSide: CriticalSide.low);
          }
          if (bounds.high != null &&
              (boundKind == BoundKind.exact ||
                  boundKind == BoundKind.gt ||
                  boundKind == BoundKind.gte) &&
              conv.value >= bounds.high!) {
            return (tier: TriageTier.critical, criticalSide: CriticalSide.high);
          }
        }
      }
      if (rangeText.isNotEmpty) {
        final inferred = compareValueToRange(
          item.value,
          rangeText,
          unit: unitRaw,
          code: code,
          nameLower: nameLower,
        );
        if (inferred != null) {
          return (tier: TriageTier.critical, criticalSide: inferred);
        }
      }
    }
    return (tier: TriageTier.critical, criticalSide: null);
  }

  if ((status.isEmpty || status == 'unknown') &&
      rawValue != null &&
      rangeText.isNotEmpty) {
    final inRng = isValueInRange(
      item.value,
      rangeText,
      unit: unitRaw,
      code: code,
      nameLower: nameLower,
    );
    if (inRng == true) {
      return (tier: TriageTier.normal, criticalSide: null);
    }
    if (inRng == null &&
        polarity == ClinicalPolarity.lowOnly &&
        (boundKind == BoundKind.gt || boundKind == BoundKind.gte)) {
      final parsed = UnitParser.parseReferenceRangeRaw(rangeText);
      if (parsed.kind == RangeKind.pair && parsed.low != null) {
        final conv = _convertValueToRangeUnit(
          rawValue,
          unitRaw,
          parsed.unitResult,
          code: code,
          nameLower: nameLower,
        );
        if (conv.compatible && conv.value >= parsed.low!) {
          return (tier: TriageTier.normal, criticalSide: null);
        }
      }
    }
    if (inRng == null &&
        polarity == ClinicalPolarity.highOnly &&
        (boundKind == BoundKind.lt || boundKind == BoundKind.lte)) {
      final parsed = UnitParser.parseReferenceRangeRaw(rangeText);
      if (parsed.kind == RangeKind.pair &&
          parsed.low != null &&
          parsed.low! <= 0 &&
          parsed.high != null) {
        final conv = _convertValueToRangeUnit(
          rawValue,
          unitRaw,
          parsed.unitResult,
          code: code,
          nameLower: nameLower,
        );
        if (conv.compatible && conv.value <= parsed.high!) {
          return (tier: TriageTier.normal, criticalSide: null);
        }
      }
    }
    if (inRng == false) {
      final inferred = compareValueToRange(
        item.value,
        rangeText,
        unit: unitRaw,
        code: code,
        nameLower: nameLower,
      );
      if (inferred != null) {
        status = inferred.name;
      }
    }
  }

  if (rawValue != null && bounds != null) {
    final conv = ClinicalMetadataRegistry.toCanonical(
      value: rawValue,
      unit: unitRaw,
      code: code,
      name: nameLower,
    );
    if (conv.compatible) {
      if (status != 'high' &&
          bounds.low != null &&
          _crossesLowStrict(conv.value, boundKind, bounds.low!)) {
        return (tier: TriageTier.critical, criticalSide: CriticalSide.low);
      }
      if (status != 'low' &&
          bounds.high != null &&
          _crossesHighStrict(conv.value, boundKind, bounds.high!)) {
        return (tier: TriageTier.critical, criticalSide: CriticalSide.high);
      }
    }
  }

  if (status.isEmpty || status == 'unknown') {
    return (tier: TriageTier.unknown, criticalSide: null);
  }
  if (status == 'abnormal') {
    return (tier: TriageTier.actionable, criticalSide: null);
  }
  if (status == 'low') {
    return polarity == ClinicalPolarity.highOnly
        ? (tier: TriageTier.nonActionableSide, criticalSide: null)
        : (tier: TriageTier.actionable, criticalSide: null);
  }
  if (status == 'high') {
    if (polarity == ClinicalPolarity.lowOnly) {
      if (ClinicalMetadataRegistry.isHdl(code: code, name: nameLower) &&
          rawValue != null) {
        if (boundKind == BoundKind.exact ||
            boundKind == BoundKind.lt ||
            boundKind == BoundKind.lte) {
          final conv = ClinicalMetadataRegistry.toCanonical(
            value: rawValue,
            unit: unitRaw,
            code: code,
            name: nameLower,
          );
          if (conv.compatible &&
              conv.value <= ClinicalMetadataRegistry.extremeHighHdlMgDl) {
            return (tier: TriageTier.nonActionableSide, criticalSide: null);
          }
          return (tier: TriageTier.actionable, criticalSide: null);
        }
        return (tier: TriageTier.actionable, criticalSide: null);
      }
      return (tier: TriageTier.nonActionableSide, criticalSide: null);
    }
    return (tier: TriageTier.actionable, criticalSide: null);
  }

  return (tier: TriageTier.unknown, criticalSide: null);
}

TriageTier classifyResultTriage(TriageInput item) =>
    classifyResultTriageDetail(item).tier;
