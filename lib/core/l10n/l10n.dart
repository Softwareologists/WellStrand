import 'package:flutter/widgets.dart';
import 'package:phr/l10n/app_localizations.dart';

export 'package:phr/core/l10n/failure_l10n.dart';
export 'package:phr/l10n/app_localizations.dart';

extension AppLocalizationsX on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);
}
