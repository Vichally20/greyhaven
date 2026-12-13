import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/app/session.dart';
import 'package:grayhaven/services/save_service.dart';
import 'package:grayhaven/sim/config/difficulty.dart';
import 'package:grayhaven/ui/menu/main_menu.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('main menu: every scene can be started; difficulty and panels switch', (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final session = Session(await SaveService.open());

    final started = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: MainMenu(session: session, thumbs: ValueNotifier(const {}), onStart: started.add)),
    ));

    expect(find.text('SELECT SCENE'), findsOneWidget);
    expect(find.text('Play'), findsNWidgets(6));
    for (var i = 0; i < 6; i++) {
      await tester.tap(find.text('Play').at(i));
    }
    expect(started, Session.missions);

    await tester.tap(find.text('Hard'));
    expect(session.difficulty.value, Difficulty.hard);

    await tester.tap(find.text('Play campaign'));
    expect(started.last, 'standoff');

    await tester.tap(find.text('Loadout'));
    await tester.pump();
    expect(find.text('LOADOUT'), findsOneWidget);
    await tester.tap(find.text('How to play'));
    await tester.pump();
    expect(find.text('HOW TO PLAY'), findsOneWidget);
  });
}
