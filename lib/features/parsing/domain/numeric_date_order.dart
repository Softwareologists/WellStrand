/// Which number comes first in an all-numeric date such as "11/12/2026".
enum NumericDateOrder {
  dayFirst,
  monthFirst;

  /// The order people in a country write, used when the document does not say.
  static NumericDateOrder forCountryCode(String? countryCode) =>
      countryCode?.trim().toUpperCase() == 'US' ? monthFirst : dayFirst;
}
