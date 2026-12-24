import 'package:material_ui/material_ui.dart';

/// Material 3 Expressive motion tokens wrapping [Springs] with reduced-motion
/// helpers that honor [MediaQuery.disableAnimationsOf].
abstract final class MotionTokens {
  static const SpringDescription expressiveFastSpatial =
      Springs.expressiveFastSpatial;
  static const SpringDescription expressiveDefaultSpatial =
      Springs.expressiveDefaultSpatial;
  static const SpringDescription expressiveSlowSpatial =
      Springs.expressiveSlowSpatial;
  static const SpringDescription standardFastEffects =
      Springs.standardFastEffects;
  static const SpringDescription standardDefaultEffects =
      Springs.standardDefaultEffects;

  static const Curve expressiveSpatialCurve = Curves.easeOutCubic;
  static const Curve standardEffectsCurve = Curves.easeOut;

  static Duration durationOrZero(BuildContext context, Duration duration) {
    return MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;
  }

  static Duration fastSpatialDuration(BuildContext context) {
    return durationOrZero(context, const Duration(milliseconds: 220));
  }

  static Duration defaultSpatialDuration(BuildContext context) {
    return durationOrZero(context, const Duration(milliseconds: 340));
  }

  static Duration fastEffectsDuration(BuildContext context) {
    return durationOrZero(context, const Duration(milliseconds: 140));
  }

  static Curve spatialCurve(BuildContext context) {
    return MediaQuery.disableAnimationsOf(context)
        ? Curves.linear
        : expressiveSpatialCurve;
  }

  static Curve effectsCurve(BuildContext context) {
    return MediaQuery.disableAnimationsOf(context)
        ? Curves.linear
        : standardEffectsCurve;
  }
}
