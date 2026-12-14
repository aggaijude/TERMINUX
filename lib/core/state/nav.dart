import 'package:flutter/foundation.dart';

/// Cross-tab navigation: a tile on DASH can open PERF at a given subsystem.
abstract final class Nav {
  static final tab = ValueNotifier<int>(0);
  static final perfSection = ValueNotifier<int>(0);

  static void openPerf(int section) {
    perfSection.value = section;
    tab.value = 1;
  }
}
