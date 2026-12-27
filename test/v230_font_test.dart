import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/theme/elysium_theme.dart';

import 'own_font.dart';

/// V2.3: every kind of control names the font of the app.
void main() {
  for (final (name, theme) in [
    ('light', Elysium.theme()),
    ('dark', Elysium.darkTheme()),
    ('FTC', Elysium.ftcTheme()),
    ('FTC dark', Elysium.ftcDarkTheme()),
  ]) {
    testWidgets('every control has the font of the app: $name', (tester) async {
      tester.view.physicalSize = const Size(1000, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final tip = GlobalKey<TooltipState>();
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        home: Builder(
          builder: (context) => Scaffold(
            appBar: AppBar(title: const Text('Title')),
            bottomNavigationBar: NavigationBar(destinations: const [
              NavigationDestination(icon: Icon(Icons.home), label: 'Bar 1'),
              NavigationDestination(icon: Icon(Icons.home), label: 'Bar 2'),
            ]),
            body: Row(children: [
              NavigationRail(
                selectedIndex: 0,
                labelType: NavigationRailLabelType.all,
                destinations: const [
                  NavigationRailDestination(
                      icon: Icon(Icons.home), label: Text('Side 1')),
                  NavigationRailDestination(
                      icon: Icon(Icons.home), label: Text('Side 2')),
                ],
              ),
              Expanded(
                child: ListView(children: [
                  FilledButton(onPressed: () {}, child: const Text('Filled')),
                  ElevatedButton(
                      onPressed: () {}, child: const Text('Elevated')),
                  OutlinedButton(
                      onPressed: () {}, child: const Text('Outlined')),
                  SegmentedButton(
                    segments: const [
                      ButtonSegment(value: 1, label: Text('One')),
                      ButtonSegment(value: 2, label: Text('Two')),
                    ],
                    selected: const {1},
                    onSelectionChanged: (_) {},
                  ),
                  const TextField(
                    decoration: InputDecoration(
                        labelText: 'Label', helperText: 'Helper'),
                  ),
                  SwitchListTile(
                    value: true,
                    onChanged: (_) {},
                    title: const Text('Switch'),
                    subtitle: const Text('Below'),
                  ),
                  const Chip(label: Text('Chip')),
                  Tooltip(
                      key: tip, message: 'Tip', child: const Text('Tipped')),
                  PopupMenuButton(
                    itemBuilder: (_) =>
                        const [PopupMenuItem(value: 1, child: Text('Item'))],
                    child: const Text('Menu'),
                  ),
                  TextButton(
                    onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: const Text('Saved'),
                        action: SnackBarAction(label: 'Undo', onPressed: () {}),
                      ),
                    ),
                    child: const Text('Say'),
                  ),
                  TextButton(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => AlertDialog(
                        title: const Text('Question'),
                        content: const Text('Details'),
                        actions: [
                          TextButton(
                              onPressed: () {}, child: const Text('Yes')),
                        ],
                      ),
                    ),
                    child: const Text('Ask'),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      ));

      await tester.tap(find.text('Say'));
      await tester.pump();
      tip.currentState!.ensureTooltipVisible();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Saved'), findsOneWidget);
      expect(find.text('Tip'), findsOneWidget);
      expectOwnFont();

      await tester.tap(find.text('Menu'));
      await tester.pumpAndSettle();
      expect(find.text('Item'), findsOneWidget);
      expectOwnFont();
      await tester.tap(find.text('Item'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Ask'));
      await tester.pumpAndSettle();
      expect(find.text('Details'), findsOneWidget);
      expectOwnFont();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  }
}
