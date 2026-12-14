import 'package:flutter/foundation.dart';

/// Fixed-size float history for graphs (spec §9: Float32List ring buffer, repaint via Listenable).
/// NaN marks a missing sample; painters break the line there instead of inventing a value.
class RingBuffer extends ChangeNotifier {
  RingBuffer(this.capacity) : _data = Float32List(capacity);

  final int capacity;
  final Float32List _data;
  int _head = 0;
  int _count = 0;

  int get length => _count;

  void add(double? v) {
    _data[_head] = v ?? double.nan;
    _head = (_head + 1) % capacity;
    if (_count < capacity) _count++;
    notifyListeners();
  }

  /// i = 0 is the oldest sample still held.
  double operator [](int i) => _data[(_head - _count + i + capacity) % capacity];

  double? get latest => _count == 0 ? null : (this[_count - 1].isNaN ? null : this[_count - 1]);

  void clear() {
    _count = 0;
    _head = 0;
    notifyListeners();
  }
}
