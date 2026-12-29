import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/normalization/unit_parser.dart';
import 'package:phr/core/utils/result.dart';

/// Converts lab result values between UCUM-style units of the same kind:
/// metric prefixes over g, mol, L, U and IU, `10*N` count multipliers, and %.
///
/// Mass and substance (mg/dL and mmol/L) convert only with a molar mass.
/// Units it does not know convert only to the identical unit. Two different
/// dimensionless units (% and mmol/mol) never convert, as their meaning
/// depends on the test.
class UcumConverter {
  const UcumConverter();

  static const _mass = 'mass';
  static const _substance = 'substance';

  static const Map<String, String> _baseAtoms = {
    'g': _mass,
    'mol': _substance,
    'Eq': 'equivalent',
    'eq': 'equivalent',
    'L': 'volume',
    'l': 'volume',
    'U': 'enzyme',
    'IU': 'enzyme',
    '[IU]': 'enzyme',
    's': 'time',
  };

  static const Map<String, double> _prefixes = {
    'f': 1e-15,
    'p': 1e-12,
    'n': 1e-9,
    'u': 1e-6,
    'm': 1e-3,
    'c': 1e-2,
    'd': 1e-1,
    'k': 1e3,
  };

  static final _multiplier = RegExp(r'^10[*^](-?\d+)[.*]?');

  bool canConvert(String from, String to, {double? molarMassGPerMol}) {
    return convert(
      1,
      from: from,
      to: to,
      molarMassGPerMol: molarMassGPerMol,
    ).isSuccess;
  }

  static ({double factor, Map<String, int> dims, bool hasUnknownAtom})
  parseUnit(String unit) {
    final parsed = _parse(unit);
    return (
      factor: parsed.factor,
      dims: parsed.dims,
      hasUnknownAtom: parsed.hasUnknownAtom,
    );
  }

  Result<double> convert(
    double value, {
    required String from,
    required String to,
    double? molarMassGPerMol,
  }) {
    final fromUnit = UnitParser.canonicalize(from);
    final toUnit = UnitParser.canonicalize(to);
    if (fromUnit == toUnit) return Success(value);
    final source = _parse(fromUnit);
    final target = _parse(toUnit);
    if (source.dims.isEmpty && target.dims.isEmpty) {
      return Failure(ValidationFailure('Cannot convert "$from" to "$to".'));
    }
    if (_sameDims(source.dims, target.dims)) {
      return Success(value * source.factor / target.factor);
    }
    if (molarMassGPerMol != null && molarMassGPerMol > 0) {
      if (_sameDims(_swap(source.dims, _mass, _substance), target.dims)) {
        return Success(
          value * source.factor / molarMassGPerMol / target.factor,
        );
      }
      if (_sameDims(_swap(source.dims, _substance, _mass), target.dims)) {
        return Success(
          value * source.factor * molarMassGPerMol / target.factor,
        );
      }
    }
    return Failure(ValidationFailure('Cannot convert "$from" to "$to".'));
  }

  static bool _sameDims(Map<String, int> a, Map<String, int> b) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (b[entry.key] != entry.value) return false;
    }
    return true;
  }

  static Map<String, int> _swap(Map<String, int> dims, String a, String b) {
    if (dims[a] != 1 || dims.containsKey(b)) return const {};
    return {
      for (final entry in dims.entries)
        if (entry.key != a) entry.key: entry.value,
      b: 1,
    };
  }

  static _ParsedUnit _parse(String unit) {
    final trimmed = unit.trim();
    if (trimmed == '%') return const _ParsedUnit(0.01, {}, false);
    final parts = trimmed.split('/');
    var factor = 1.0;
    var hasUnknownAtom = false;
    final dims = <String, int>{};
    for (var i = 0; i < parts.length; i++) {
      final term = _parseTerm(parts[i].trim());
      final sign = i == 0 ? 1 : -1;
      factor = sign == 1 ? factor * term.factor : factor / term.factor;
      hasUnknownAtom = hasUnknownAtom || term.hasUnknownAtom;
      for (final entry in term.dims.entries) {
        final exponent = (dims[entry.key] ?? 0) + sign * entry.value;
        if (exponent == 0) {
          dims.remove(entry.key);
        } else {
          dims[entry.key] = exponent;
        }
      }
    }
    return _ParsedUnit(factor, dims, hasUnknownAtom);
  }

  static _ParsedUnit _parseTerm(String term) {
    var rest = term;
    var factor = 1.0;
    final multiplier = _multiplier.firstMatch(rest);
    if (multiplier != null) {
      factor = _pow10(int.parse(multiplier.group(1)!));
      rest = rest.substring(multiplier.end);
    }
    if (rest.isEmpty) return _ParsedUnit(factor, const {}, false);
    final base = _baseAtoms[rest];
    if (base != null) return _ParsedUnit(factor, {base: 1}, false);
    final prefix = _prefixes[rest[0]];
    final prefixedBase = rest.length > 1 ? _baseAtoms[rest.substring(1)] : null;
    if (prefix != null && prefixedBase != null) {
      return _ParsedUnit(factor * prefix, {prefixedBase: 1}, false);
    }
    return _ParsedUnit(factor, {'atom:$rest': 1}, true);
  }

  static double _pow10(int exponent) {
    var result = 1.0;
    for (var i = 0; i < exponent.abs(); i++) {
      result *= 10;
    }
    return exponent < 0 ? 1 / result : result;
  }
}

class _ParsedUnit {
  const _ParsedUnit(this.factor, this.dims, this.hasUnknownAtom);

  final double factor;
  final Map<String, int> dims;
  final bool hasUnknownAtom;
}
