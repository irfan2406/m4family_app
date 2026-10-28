import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m4_mobile/presentation/widgets/lazy_indexed_stack.dart';

/// The portal shells build each tab the first time it is opened (hidden tabs
/// used to fetch their data and photos at launch), then keep it alive.
class _Tab extends StatefulWidget {
  const _Tab(this.name, this.log);
  final String name;
  final List<String> log;
  @override
  State<_Tab> createState() => _TabState();
}

class _TabState extends State<_Tab> {
  int taps = 0;
  @override
  void initState() {
    super.initState();
    widget.log.add('built ${widget.name}');
  }

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => setState(() => taps++),
    child: Text('${widget.name} $taps'),
  );
}

void main() {
  testWidgets('tabs build on first open and keep their state', (t) async {
    final log = <String>[];
    var index = 0;
    late StateSetter setIndex;
    await t.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, set) {
            setIndex = set;
            return LazyIndexedStack(
              index: index,
              alwaysBuilt: const {2},
              children: [
                _Tab('home', log),
                _Tab('properties', log),
                _Tab('notifications', log),
              ],
            );
          },
        ),
      ),
    );

    // Launch: the home and the always-built tab only.
    expect(log, ['built home', 'built notifications']);

    await t.tap(find.text('home 0'));
    await t.pump();
    expect(find.text('home 1'), findsOneWidget);

    setIndex(() => index = 1);
    await t.pump();
    expect(log, ['built home', 'built notifications', 'built properties']);

    // Back home: same state, not rebuilt.
    setIndex(() => index = 0);
    await t.pump();
    expect(find.text('home 1'), findsOneWidget);
    expect(log.where((l) => l == 'built home'), hasLength(1));
  });
}
