import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:the_app/widgets/section_reset.dart';

/// A scrolling list with a *reach mode* for one-handed use (U3): pulling
/// the list down while it's already at its top shifts it down, so its first
/// rows come within thumb reach.
///
/// - Entering takes a new gesture that starts at the top: scrolling towards
///   the top from further down stops at the normal top, as usual.
/// - In reach mode the list stays shifted; any scroll the other way leaves
///   the mode and the list snaps back to its normal top. There's no
///   half-way position: a small pull springs back.
/// - Short lists work the same: they're padded below to a screen's height.
///
/// Under a [SectionReset], the list also returns to its normal top when the
/// reset fires (e.g. on going to the section again, G13).
class PullDownList extends StatefulWidget {
  /// How far the list shifts down in reach mode, as a share of its height
  /// (about one row more than the first 20%, U4).
  static const reach = 0.28;

  /// How far a pull from the top must go to enter reach mode.
  static const enterDistance = 24.0;

  final List<Widget> slivers;

  /// This list's shift in reach mode, as a share of its height (e.g. more
  /// for big rows).
  final double reachShare;

  /// Space below the last row (e.g. to clear floating buttons).
  final double bottomSpace;

  /// How far beyond the screen rows are built (see
  /// [ScrollView.cacheExtent]); larger keeps rows ready for [reveal].
  final double? cacheExtent;

  /// Where it opens, past its normal top (e.g. the planner at the current
  /// hour).
  final double initialOffset;

  const PullDownList({
    super.key,
    required this.slivers,
    this.bottomSpace = 0,
    this.cacheExtent,
    this.reachShare = reach,
    this.initialOffset = 0,
  });

  /// A plain list of [children] (like a `ListView`), with reach mode.
  PullDownList.children({
    super.key,
    required List<Widget> children,
    this.bottomSpace = 0,
    this.initialOffset = 0,
  })  : slivers = [SliverList.list(children: children)],
        cacheExtent = null,
        reachShare = reach;

  /// Scrolls the list around [row] just enough to show it whole, with
  /// [obscuredBottom] of the list's bottom treated as covered (e.g. by a
  /// sheet). Leaves reach mode if needed; never moves into its space.
  static void reveal(BuildContext row, {double obscuredBottom = 0}) {
    row
        .findAncestorStateOfType<_PullDownListState>()
        ?._reveal(row, obscuredBottom);
  }

  /// Scrolls the list that [inside] is in back to its normal top,
  /// smoothly (e.g. a "back to top" button).
  static Future<void> scrollToTop(BuildContext inside) async {
    await inside.findAncestorStateOfType<_PullDownListState>()?._scrollToTop();
  }

  /// How far down the list that [inside] is in has scrolled from its
  /// normal top, in pixels (0 at the top or in reach mode).
  static double scrolledOf(BuildContext inside) =>
      inside.findAncestorStateOfType<_PullDownListState>()?._scrolled ?? 0;

  @override
  State<PullDownList> createState() => _PullDownListState();
}

class _PullDownListState extends State<PullDownList> {
  ScrollController? _controller;

  /// Height of the space above the list (the reach-mode shift). Fixed once
  /// known, so the list doesn't jump when the visible height changes (e.g.
  /// the keyboard).
  double? _top;

  /// In reach mode: shifted down, first rows in thumb reach.
  bool _inReach = false;

  /// Whether the current gesture started with the list at its normal top
  /// (or in reach mode): only then may it move into the space above.
  bool _gestureFromTop = false;

  /// Where the current gesture started.
  double _gestureStart = 0;

  Listenable? _reset;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reset = SectionReset.maybeOf(context);
    if (!identical(reset, _reset)) {
      _reset?.removeListener(_toTop);
      _reset = reset?..addListener(_toTop);
    }
  }

  @override
  void dispose() {
    _reset?.removeListener(_toTop);
    _controller?.dispose();
    super.dispose();
  }

  /// Back to the normal top, out of reach mode.
  void _toTop() {
    _inReach = false;
    final controller = _controller, top = _top;
    if (controller == null || top == null || !controller.hasClients) return;
    if (controller.offset < top) controller.jumpTo(top);
  }

  double get _scrolled {
    final controller = _controller, top = _top;
    if (controller == null || top == null || !controller.hasClients) return 0;
    return (controller.offset - top).clamp(0, double.infinity);
  }

  Future<void> _scrollToTop() async {
    _inReach = false;
    final controller = _controller, top = _top;
    if (controller == null || top == null || !controller.hasClients) return;
    await controller.animateTo(
      top,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
    );
  }

  void _reveal(BuildContext row, double obscuredBottom) {
    final controller = _controller, top = _top;
    final box = row.findRenderObject();
    if (controller == null || top == null || box == null) return;
    if (!controller.hasClients || !box.attached) return;
    final viewport = RenderAbstractViewport.of(box);
    final position = controller.position;
    final atTop = viewport.getOffsetToReveal(box, 0).offset;
    final atBottom = viewport.getOffsetToReveal(box, 1).offset + obscuredBottom;
    final double target;
    if (position.pixels > atTop) {
      target = atTop;
    } else if (position.pixels < atBottom) {
      target = atBottom;
    } else {
      return; // already in view
    }
    _inReach = false;
    controller.animateTo(
      target.clamp(top, math.max(top, position.maxScrollExtent)),
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  /// May the list move into the space above its rows right now?
  bool get _spaceAllowed => _inReach || _gestureFromTop;

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    final top = _top!, offset = notification.metrics.pixels;
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _gestureStart = offset;
      _gestureFromTop = _inReach || (offset - top).abs() < 0.5;
    } else if (notification is ScrollEndNotification) {
      // Where the list came to rest: in the space above its rows means
      // reach mode (the snap below puts it fully there or not at all).
      _inReach = offset < top - 0.5;
      _gestureFromTop = false;
    }
    return false;
  }

  /// Where a list let go of at [pixels] snaps to, or null to scroll on as
  /// usual. Decided as the finger lets go, so the snap starts at once.
  double? _snapTarget(double pixels) {
    final top = _top!;
    if (_inReach) {
      // Any scroll the other way leaves reach mode: back to the normal top
      // (unless it went on into the list).
      return pixels > _gestureStart + 0.5 && pixels < top ? top : null;
    }
    if (_gestureFromTop && pixels < top - 0.5) {
      // A pull from the top: far enough enters reach mode, else back.
      return top - pixels >= PullDownList.enterDistance ? 0 : top;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final top =
            _top ??= (box.maxHeight * widget.reachShare).floorToDouble();
        final controller = _controller ??= _OpeningController(
          initialScrollOffset: top + widget.initialOffset,
        );
        return NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: CustomScrollView(
            controller: controller,
            cacheExtent: widget.cacheExtent,
            physics: _ReachPhysics(
              top: top,
              spaceAllowed: () => _spaceAllowed,
              snapTarget: _snapTarget,
            ),
            slivers: [
              SliverToBoxAdapter(child: SizedBox(height: top)),
              ...widget.slivers,
              // At least enough below the rows that the list can always be
              // scrolled up to its normal top.
              SliverLayoutBuilder(
                builder: (context, constraints) {
                  final rows = constraints.precedingScrollExtent - top;
                  // Room for the buttons, and always for the phone's own
                  // bar (gesture or buttons) on pages that reach under it
                  // (the last row, Security's Hub, sat hidden
                  // under it).
                  final room =
                      widget.bottomSpace + MediaQuery.paddingOf(context).bottom;
                  // Rounded up: with fractional sizes (e.g. Pip's
                  // room, in whole device pixels, below the menu) the end
                  // could come out a hair short of the normal top, and the
                  // list kept trying to settle back there, every frame.
                  final fill = math.max(
                    room,
                    (constraints.viewportMainAxisExtent - rows).ceilToDouble(),
                  );
                  return SliverToBoxAdapter(child: SizedBox(height: fill));
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

/// A list's controller whose start ([initialScrollOffset]) is kept to
/// the list: asked to open further down than it goes (the timeline late
/// in the day), it opens at its end, rather than past it and then
/// scrolling back there in sight.
class _OpeningController extends ScrollController {
  _OpeningController({super.initialScrollOffset});

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) =>
      _OpeningPosition(
        physics: physics,
        context: context,
        initialPixels: initialScrollOffset,
        oldPosition: oldPosition,
        debugLabel: debugLabel,
      );
}

class _OpeningPosition extends ScrollPositionWithSingleContext {
  _OpeningPosition({
    required super.physics,
    required super.context,
    super.initialPixels,
    super.oldPosition,
    super.debugLabel,
  });

  bool _placed = false;

  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    // Once, on its first layout: within the list from the start.
    final placing = !_placed;
    _placed = true;
    final accepted =
        super.applyContentDimensions(minScrollExtent, maxScrollExtent);
    if (placing && pixels > maxScrollExtent) {
      correctPixels(maxScrollExtent);
      // Laid out again at it: the rows were already placed for the
      // offset asked for, and drawn there (the timeline's end halfway up
      // the screen, opened from a late reminder).
      return false;
    }
    return accepted;
  }
}

/// Scrolls as usual, except that the space above the rows (offsets below
/// [top]) is a wall unless [spaceAllowed]: scrolling towards the top from
/// further down stops at the normal top. On letting go, snaps to where
/// [snapTarget] says, unless a fling carries the list on into its rows.
class _ReachPhysics extends ScrollPhysics {
  final double top;
  final bool Function() spaceAllowed;
  final double? Function(double pixels) snapTarget;

  /// Quick, without overshoot (critically damped): about 0.15 s.
  static const _snap = SpringDescription(mass: 1, stiffness: 900, damping: 60);

  const _ReachPhysics({
    required this.top,
    required this.spaceAllowed,
    required this.snapTarget,
    super.parent,
  });

  @override
  _ReachPhysics applyTo(ScrollPhysics? ancestor) => _ReachPhysics(
        top: top,
        spaceAllowed: spaceAllowed,
        snapTarget: snapTarget,
        parent: buildParent(
          const AlwaysScrollableScrollPhysics().applyTo(ancestor),
        ),
      );

  @override
  double applyBoundaryConditions(ScrollMetrics position, double value) {
    if (!spaceAllowed() && value < top && value < position.pixels) {
      // Moving into the space above: stop at the normal top.
      return position.pixels <= top ? value - position.pixels : value - top;
    }
    return super.applyBoundaryConditions(position, value);
  }

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    final usual = super.createBallisticSimulation(position, velocity);
    final target = snapTarget(position.pixels);
    if (target == null) return usual;
    // A fling up the list that would carry on past the top: let it.
    if (target == top &&
        usual != null &&
        usual.x(double.infinity) > top + toleranceFor(position).distance) {
      return usual;
    }
    if ((position.pixels - target).abs() < toleranceFor(position).distance) {
      return null;
    }
    return ScrollSpringSimulation(
      _snap,
      position.pixels,
      target,
      0,
      tolerance: toleranceFor(position),
    );
  }
}
