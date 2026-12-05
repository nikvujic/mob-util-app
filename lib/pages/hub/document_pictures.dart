import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:the_app/core/theme.dart';
import 'package:the_app/models/document_item.dart';
import 'package:the_app/providers/documents_provider.dart';

/// A document's picture, turned as it's set, filling its box (cropped to
/// it); a placeholder while it's read, or if it's missing.
class DocThumb extends ConsumerWidget {
  final DocPicture picture;

  /// Its decoded width, to keep memory low (a thumbnail needs little).
  final int cacheWidth;
  final BoxFit fit;

  /// The placeholder's colour while it's read, or null for the theme's
  /// background with an icon. On a barcode's white page, white (the
  /// theme's dark background flashed black there).
  final Color? background;

  const DocThumb({
    super.key,
    required this.picture,
    this.cacheWidth = 240,
    this.fit = BoxFit.cover,
    this.background,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final placeholder = ColoredBox(
      key: const Key('docThumbPlaceholder'),
      color: background ?? colors.background,
      child: background != null
          ? const SizedBox.expand()
          : Center(child: Icon(Icons.image_outlined, color: colors.textHint)),
    );
    final bytes = ref.watch(documentPictureProvider(picture.id)).valueOrNull;
    if (bytes == null) return placeholder;
    return RotatedBox(
      quarterTurns: picture.turns,
      child: Image.memory(
        bytes,
        cacheWidth: cacheWidth,
        fit: fit,
        gaplessPlayback: true,
        // Read but not yet decoded: the placeholder still, then the
        // picture fades in (no empty gap between them).
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (wasSynchronouslyLoaded) return child;
          return Stack(
            fit: StackFit.passthrough,
            children: [
              if (frame == null) Positioned.fill(child: placeholder),
              AnimatedOpacity(
                opacity: frame == null ? 0 : 1,
                duration: const Duration(milliseconds: 150),
                child: child,
              ),
            ],
          );
        },
        errorBuilder: (_, __, ___) => ColoredBox(
          color: colors.background,
          child: Icon(Icons.broken_image_outlined, color: colors.textHint),
        ),
      ),
    );
  }
}

/// A document's pictures, full screen: swiped between, pinched to zoom
/// (or tapped twice: in and out; or tapped, then held and dragged: down
/// in, up out), turned as they're set. Opens on [initial].
class DocumentViewer extends StatefulWidget {
  final List<DocPicture> pictures;
  final int initial;
  final String title;

  const DocumentViewer({
    super.key,
    required this.pictures,
    this.initial = 0,
    this.title = '',
  });

  @override
  State<DocumentViewer> createState() => _DocumentViewerState();
}

class _DocumentViewerState extends State<DocumentViewer> {
  late final _pages = PageController(initialPage: widget.initial);
  late int _at = widget.initial;
  bool _zoomed = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.pictures.length;
    return Scaffold(
      backgroundColor: ViewerColours.background,
      appBar: AppBar(
        backgroundColor: ViewerColours.background,
        foregroundColor: ViewerColours.foreground,
        title: Text(
          count > 1 ? '${_at + 1} of $count' : widget.title,
          key: const Key('documentViewerTitle'),
        ),
      ),
      body: PageView.builder(
        controller: _pages,
        itemCount: count,
        // Zoomed in, a drag moves the picture, not to the next one.
        physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
        onPageChanged: (i) => setState(() => _at = i),
        itemBuilder: (context, i) => _Zoomable(
          key: Key('documentViewer-${widget.pictures[i].id}'),
          onZoomed: (zoomed) {
            if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
          },
          child: Center(
            child: DocThumb(
              picture: widget.pictures[i],
              cacheWidth: 2000,
              fit: BoxFit.contain,
            ),
          ),
        ),
      ),
    );
  }
}

/// A picture pinched to zoom; dragged only while zoomed in (else the drag
/// is the viewer's swipe). Tapped twice, zoomed in there (or back out);
/// tapped, then held and dragged, zoomed about that point, down in and
/// up out. Tells [onZoomed] when zoomed in or not changes.
class _Zoomable extends StatefulWidget {
  final Widget child;
  final ValueChanged<bool> onZoomed;

  const _Zoomable({super.key, required this.child, required this.onZoomed});

  @override
  State<_Zoomable> createState() => _ZoomableState();
}

class _ZoomableState extends State<_Zoomable>
    with SingleTickerProviderStateMixin {
  static const _maxScale = 6.0;

  /// Tapped twice: zoomed in this far.
  static const _tapScale = 2.5;

  final _transform = TransformationController();
  late final AnimationController _glide;
  Animation<Matrix4>? _towards;
  bool _zoomed = false;
  Size _size = Size.zero;

  // A held second tap's drag: where it started, and the view then.
  Offset _focus = Offset.zero;
  Matrix4 _from = Matrix4.identity();

  @override
  void initState() {
    super.initState();
    _glide = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 220))
      ..addListener(_glided);
  }

  @override
  void dispose() {
    _glide.dispose();
    _transform.dispose();
    super.dispose();
  }

  void _check() {
    final zoomed = _transform.value.getMaxScaleOnAxis() > 1.01;
    if (zoomed == _zoomed) return;
    setState(() => _zoomed = zoomed);
    widget.onZoomed(zoomed);
  }

  void _glided() {
    final to = _towards;
    if (to == null) return;
    _transform.value = to.value;
    _check();
  }

  /// [scale] about [focus] (a point on the screen), from the view
  /// [from]: kept within 1 to [_maxScale], the picture's edges never in
  /// from the screen's.
  Matrix4 _zoomedAbout(Matrix4 from, Offset focus, double scale) {
    final was = from.getMaxScaleOnAxis();
    final to = scale.clamp(1.0, _maxScale);
    final k = to / was;
    final t = from.getTranslation();
    // The point under the focus stays under it.
    var x = focus.dx - (focus.dx - t.x) * k;
    var y = focus.dy - (focus.dy - t.y) * k;
    x = x.clamp(_size.width - _size.width * to, 0.0).toDouble();
    y = y.clamp(_size.height - _size.height * to, 0.0).toDouble();
    return Matrix4.identity()
      ..translate(x, y)
      ..scale(to, to, 1);
  }

  void _doubleTap(Offset at) {
    _glide.stop();
    final from = _transform.value.clone();
    final to = _zoomed
        ? Matrix4.identity()
        : _zoomedAbout(Matrix4.identity(), at, _tapScale);
    _towards = Matrix4Tween(begin: from, end: to)
        .animate(CurvedAnimation(parent: _glide, curve: Curves.easeOut));
    _glide.forward(from: 0);
  }

  void _dragStart(Offset at) {
    _glide.stop();
    _towards = null;
    _focus = at;
    _from = _transform.value.clone();
  }

  void _dragBy(double dy) {
    final scale = _from.getMaxScaleOnAxis() * math.exp(dy / 150);
    _transform.value = _zoomedAbout(_from, _focus, scale);
    _check();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        _size = box.biggest;
        return RawGestureDetector(
          gestures: {
            _TapThenDrag: GestureRecognizerFactoryWithHandlers<_TapThenDrag>(
              () => _TapThenDrag(),
              (r) => r
                ..onDoubleTap = _doubleTap
                ..onDragStart = _dragStart
                ..onDragBy = _dragBy,
            ),
          },
          child: InteractiveViewer(
            transformationController: _transform,
            maxScale: _maxScale,
            panEnabled: _zoomed,
            onInteractionStart: (_) => _glide.stop(),
            onInteractionUpdate: (_) => _check(),
            onInteractionEnd: (_) => _check(),
            child: widget.child,
          ),
        );
      });
}

/// A tap, then a second one soon after and near it: the second one is
/// this recognizer's (not the picture's pan or the pages' swipe). Let go
/// where it was, [onDoubleTap]; dragged, [onDragStart] then [onDragBy]
/// with how far down it's gone (up is less than zero).
class _TapThenDrag extends OneSequenceGestureRecognizer {
  void Function(Offset at)? onDoubleTap;
  void Function(Offset at)? onDragStart;
  void Function(double dy)? onDragBy;

  // The first tap: where it went down and up, and how long it counts.
  Offset? _firstDown;
  Offset? _tappedAt;
  Timer? _waiting;

  // The second, held: where, and whether it's become a drag.
  Offset? _secondAt;
  Offset? _secondLocal;
  bool _dragging = false;
  int? _pointer;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (_pointer != null) {
      // A second finger: a pinch, not this.
      _forget();
      resolve(GestureDisposition.rejected);
      return;
    }
    final tapped = _tappedAt;
    _pointer = event.pointer;
    startTrackingPointer(event.pointer, event.transform);
    if (tapped != null && (event.position - tapped).distance < kDoubleTapSlop) {
      _waiting?.cancel();
      _tappedAt = null;
      _secondAt = event.position;
      _secondLocal = event.localPosition;
      _dragging = false;
      resolve(GestureDisposition.accepted);
    } else {
      _tappedAt = null;
      _firstDown = event.position;
    }
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _pointer) return;
    final second = _secondAt;
    if (event is PointerMoveEvent) {
      if (second != null) {
        final dy = event.position.dy - second.dy;
        if (!_dragging && (event.position - second).distance > kTouchSlop) {
          _dragging = true;
          onDragStart?.call(_secondLocal!);
        }
        if (_dragging) onDragBy?.call(dy);
      } else if (_firstDown != null &&
          (event.position - _firstDown!).distance > kTouchSlop) {
        // Moved: a swipe or a pan, no tap.
        _forget();
        resolve(GestureDisposition.rejected);
        stopTrackingPointer(event.pointer);
      }
    } else if (event is PointerUpEvent) {
      if (second != null) {
        if (!_dragging) onDoubleTap?.call(_secondLocal!);
        _forget();
      } else if (_firstDown != null) {
        _tappedAt = event.position;
        _firstDown = null;
        _waiting?.cancel();
        _waiting = Timer(kDoubleTapTimeout, () => _tappedAt = null);
        // Not claimed: the tap's anyone else's too.
        resolve(GestureDisposition.rejected);
      }
      stopTrackingPointer(event.pointer);
    } else if (event is PointerCancelEvent) {
      _forget();
      stopTrackingPointer(event.pointer);
    }
  }

  void _forget() {
    _firstDown = null;
    _secondAt = null;
    _secondLocal = null;
    _dragging = false;
  }

  @override
  void rejectGesture(int pointer) {
    if (pointer == _pointer && _secondAt == null) {
      _firstDown = null;
    }
    stopTrackingPointer(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) => _pointer = null;

  @override
  void dispose() {
    _waiting?.cancel();
    super.dispose();
  }

  @override
  String get debugDescription => 'tap then drag';
}
