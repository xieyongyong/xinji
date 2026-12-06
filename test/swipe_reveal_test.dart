import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xinji/ui/widgets/swipe_reveal.dart';

void main() {
  testWidgets('left swipe reveals red remove action without deleting',
      (tester) async {
    var taps = 0;
    var deletes = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SwipeReveal(
          onTap: () => taps++,
          onDelete: () => deletes++,
          child: const SizedBox(
            height: 48,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('基本工资'),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final row = find.byType(SwipeReveal);
    await tester.drag(row, const Offset(-100, 0));
    await tester.pumpAndSettle();

    expect(deletes, 0);
    expect(find.byTooltip('移除此项'), findsOneWidget);
    final button = tester.widget<IconButton>(find.byType(IconButton));
    expect(button.icon, isA<Icon>());
    expect((button.icon as Icon).icon, Icons.remove_circle_outline);
    expect((button.icon as Icon).color,
        Theme.of(tester.element(row)).colorScheme.error);

    await tester.tap(find.byTooltip('移除此项'));
    await tester.pumpAndSettle();
    expect(deletes, 1);
    expect(taps, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('short swipe returns to row and tap still edits', (tester) async {
    var taps = 0;
    var deletes = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SwipeReveal(
          onTap: () => taps++,
          onDelete: () => deletes++,
          child: const SizedBox(height: 48, child: Text('个税')),
        ),
      ),
    ));
    final row = find.byType(SwipeReveal);
    final gesture = await tester.startGesture(tester.getCenter(row));
    await gesture.moveBy(const Offset(-32, 0),
        timeStamp: const Duration(milliseconds: 300));
    await gesture.up(timeStamp: const Duration(milliseconds: 320));
    await tester.pumpAndSettle();
    expect(deletes, 0);
    expect(taps, 0);

    await tester.tap(find.text('个税'));
    expect(taps, 1);
    expect(tester.takeException(), isNull);
  });
}
