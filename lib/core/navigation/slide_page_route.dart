import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';

/// Smooth transition from right to left (and left to right on pop).
/// On iOS: natively enables edge swipe-to-back (balayage gauche -> droite pour pop).
/// On Android and other platforms: uses custom slide transition.
class SlideRightToLeftRoute<T> extends PageRoute<T>
    with CupertinoRouteTransitionMixin<T> {
  final Widget page;

  SlideRightToLeftRoute({
    required this.page,
    super.settings,
  });

  @override
  Widget buildContent(BuildContext context) => page;

  @override
  String? get title => null;

  @override
  bool get maintainState => true;

  @override
  bool canTransitionFrom(TransitionRoute<dynamic> previousRoute) {
    return previousRoute is PageRoute<dynamic>;
  }

  @override
  bool canTransitionTo(TransitionRoute<dynamic> nextRoute) {
    // Ne pas animer de transition secondaire (slide vers la gauche)
    // lorsqu'un modal bottom sheet, popup ou dialogue est affiché par-dessus.
    return nextRoute is PageRoute<dynamic> && !nextRoute.fullscreenDialog;
  }

  @override
  bool get popGestureEnabled =>
      defaultTargetPlatform == TargetPlatform.iOS && super.popGestureEnabled;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 340);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 280);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // Sur iOS uniquement : active la transition et le geste de balayage gauche -> droite
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return super.buildTransitions(
        context,
        animation,
        secondaryAnimation,
        child,
      );
    }

    // Sur Android et autres plateformes : vrai glissement fluide de la droite vers la gauche + léger parallaxe
    final primaryCurve = CurvedAnimation(
      parent: animation,
      curve: Curves.fastEaseInToSlowEaseOut,
      reverseCurve: Curves.easeInCubic,
    );
    final secondaryCurve = CurvedAnimation(
      parent: secondaryAnimation,
      curve: Curves.fastEaseInToSlowEaseOut,
      reverseCurve: Curves.easeInCubic,
    );

    final primarySlide = Tween<Offset>(
      begin: const Offset(1.0, 0.0),
      end: Offset.zero,
    ).animate(primaryCurve);

    final secondarySlide = Tween<Offset>(
      begin: Offset.zero,
      end: const Offset(-0.22, 0.0),
    ).animate(secondaryCurve);

    return SlideTransition(
      position: secondarySlide,
      child: SlideTransition(
        position: primarySlide,
        child: RepaintBoundary(child: child),
      ),
    );
  }
}
