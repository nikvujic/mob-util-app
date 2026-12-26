import 'package:flutter/material.dart';
import 'package:the_app/widgets/pull_down_list.dart';

/// A "back to top" button over a long [PullDownList] in [child]:
/// shown only once it's scrolled far (more than [screens] screens down),
/// at the bottom right (always there); a tap scrolls up
/// smoothly. The list leaves [room] at its end, so the button never covers
/// the last entries.
class BackToTop extends StatefulWidget {
  final Widget child;
  final double screens;

  /// False: kept away (e.g. selection mode's buttons are in its place).
  final bool enabled;

  const BackToTop({
    super.key,
    required this.child,
    this.screens = 2,
    this.enabled = true,
  });

  /// What the list leaves free at its end ([PullDownList.bottomSpace]):
  /// the button, its margin and a gap.
  static const room = 40.0 + 16 + 16;

  @override
  State<BackToTop> createState() => _BackToTopState();
}

class _BackToTopState extends State<BackToTop> {
  bool _shown = false;

  /// Somewhere inside the list, to reach it.
  BuildContext? _inside;

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    final inside = notification.context;
    if (inside == null) return false;
    _inside = inside;
    final far = PullDownList.scrolledOf(inside) >
        widget.screens * notification.metrics.viewportDimension;
    if (far != _shown) setState(() => _shown = far);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.paddingOf(context).bottom;
    final shown = _shown && widget.enabled;
    return Stack(
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: widget.child,
        ),
        Positioned(
          bottom: 16 + inset,
          right: 16,
          child: ExcludeSemantics(
            excluding: !shown,
            child: AnimatedScale(
              scale: shown ? 1 : 0,
              duration: const Duration(milliseconds: 150),
              child: FloatingActionButton.small(
                key: const Key('backToTop'),
                heroTag: null,
                tooltip: 'Back to top',
                onPressed: shown
                    ? () {
                        final inside = _inside;
                        if (inside != null && inside.mounted) {
                          PullDownList.scrollToTop(inside);
                        }
                      }
                    : null,
                child: const Icon(Icons.vertical_align_top),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
