import 'package:flutter/widgets.dart';

/// Whether the person asked their phone for less movement: "Reduce Motion"
/// on an iPhone, "Remove animations" on Android. Decorative animations (the
/// opening zoom, the light across "Tap to open") are skipped when true.
bool reduceMotionOf(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context) ||
    View.of(context).platformDispatcher.accessibilityFeatures.reduceMotion;
