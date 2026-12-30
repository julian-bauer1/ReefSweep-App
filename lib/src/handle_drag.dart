import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Reserve only touches starting on handles, before the enclosing Scrollable
/// sees a vertical drag. A touch in empty space is never claimed.
class HandleDrag extends StatelessWidget {
  final int? Function(Offset) hit;
  final void Function(int, Offset) onStart;
  final ValueChanged<Offset> onMove;
  final VoidCallback onEnd;
  final Widget child;
  const HandleDrag(
      {super.key,
      required this.hit,
      required this.onStart,
      required this.onMove,
      required this.onEnd,
      required this.child});
  @override
  Widget build(BuildContext context) => RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: {
        _HandleRecognizer:
            GestureRecognizerFactoryWithHandlers<_HandleRecognizer>(
                _HandleRecognizer.new,
                (recognizer) => recognizer.widget = this),
      },
      child: child);
}

class _HandleRecognizer extends OneSequenceGestureRecognizer {
  late HandleDrag widget;
  int? _pointer;
  late int _handle;
  late Offset _down;
  bool _won = false;
  bool _moved = false;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (event.buttons != kPrimaryButton) return;
    if (_pointer != null) {
      // A second finger must not steal or scroll the selected handle.
      super.addAllowedPointer(event);
      resolvePointer(event.pointer, GestureDisposition.accepted);
      stopTrackingPointer(event.pointer);
      return;
    }
    final handle = widget.hit(event.localPosition);
    if (handle == null) return;
    _handle = handle;
    _down = event.localPosition;
    _pointer = event.pointer;
    super.addAllowedPointer(event);
    resolvePointer(event.pointer, GestureDisposition.accepted);
  }

  @override
  void acceptGesture(int pointer) {
    if (pointer != _pointer) return;
    _won = true;
    widget.onStart(_handle, _down);
  }

  @override
  void rejectGesture(int pointer) => stopTrackingPointer(pointer);

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _pointer) return;
    if (event is PointerMoveEvent && _won) {
      if (!_moved && (event.localPosition - _down).distance < 3) return;
      _moved = true;
      widget.onMove(event.localPosition);
    }
    stopTrackingIfPointerNoLongerDown(event);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _pointer = null;
    if (_won) widget.onEnd();
    _won = false;
    _moved = false;
  }

  @override
  String get debugDescription => 'ReefSweep handle';
}
