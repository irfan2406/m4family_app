import 'package:flutter/widgets.dart';

/// An [IndexedStack] that builds each tab the first time it is shown, then
/// keeps it alive (state, scroll position, loaded data) exactly as
/// [IndexedStack] does.
///
/// The portal shells used a plain [IndexedStack], which builds EVERY tab at
/// launch: hidden tabs (Properties, Communities, Content Hub, …) fetched their
/// data and multi-MB photos at the same moment as the home screen, so the
/// home's own banner and cards waited behind downloads nobody was looking at.
///
/// [alwaysBuilt] tabs are built from the start regardless — for a tab whose
/// mere presence matters (the customer Notifications list keeps the sidebar's
/// unread badge fresh).
class LazyIndexedStack extends StatefulWidget {
  const LazyIndexedStack({
    super.key,
    required this.index,
    required this.children,
    this.alwaysBuilt = const {},
  });

  final int index;
  final List<Widget> children;
  final Set<int> alwaysBuilt;

  @override
  State<LazyIndexedStack> createState() => _LazyIndexedStackState();
}

class _LazyIndexedStackState extends State<LazyIndexedStack> {
  final Set<int> _built = {};

  @override
  Widget build(BuildContext context) {
    _built
      ..add(widget.index)
      ..addAll(widget.alwaysBuilt);
    return IndexedStack(
      index: widget.index,
      children: [
        for (var i = 0; i < widget.children.length; i++)
          _built.contains(i) ? widget.children[i] : const SizedBox.shrink(),
      ],
    );
  }
}
