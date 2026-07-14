import 'package:flutter/cupertino.dart';

/// The app's page transition: the native Cupertino slide. One motion model
/// everywhere — Heroes (the book cover) fly naturally over the slide instead
/// of fighting a fade/scale — and the mixin brings the interactive
/// left-edge swipe-back gesture on every screen for free.
class KaPageRoute<T> extends PageRoute<T>
    with CupertinoRouteTransitionMixin<T> {
  KaPageRoute({required this.builder, super.settings});

  final WidgetBuilder builder;

  @override
  Widget buildContent(BuildContext context) => builder(context);

  @override
  bool get maintainState => true;

  @override
  String? get title => null;
}
