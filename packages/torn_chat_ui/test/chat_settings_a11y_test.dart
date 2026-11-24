import 'dart:ui' show Tristate;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:torn_chat_ui/widgets/chat_alert_row.dart';
import 'package:torn_chat_ui/widgets/chat_appearance_widgets.dart';
import 'package:torn_chat_ui/widgets/chat_help.dart';
import 'package:torn_chat_ui/widgets/chat_theme.dart';
import 'package:torn_chat_ui/widgets/chat_scope.dart';

import 'chat_fakes.dart';

SemanticsNode _node(Pattern label) => find.semantics.byLabel(label).evaluate().single;

Tristate _toggled(Pattern label) => _node(label).getSemanticsData().flagsCollection.isToggled;

void main() {
  useTempPathProvider();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    resetTestChat(fakeChatRuntime());
  });

  tearDown(resetTestChat);

  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view
      ..physicalSize = const Size(412, 3000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: ChatTheme(child: child)));
    await tester.pump();
  }

  testWidgets('an alert row is one switch that the screen reader can flip', (tester) async {
    final semantics = tester.ensureSemantics();
    var on = false;
    await pump(
      tester,
      Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => AlertRow(
            title: 'DM notifications',
            subtitle: 'Private messages',
            value: on,
            onChanged: (v) => setState(() => on = v),
          ),
        ),
      ),
    );

    final row = RegExp('DM notifications');
    expect(_toggled(row), Tristate.isFalse);
    expect(_node(row).rect.height, greaterThanOrEqualTo(48));
    tester.semantics.tap(find.semantics.byLabel(row));
    await tester.pump();
    expect(on, isTrue);
    expect(_toggled(row), Tristate.isTrue);
    semantics.dispose();
  });

  testWidgets('chat text size slider has a name and steps by 10%', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, const Scaffold(body: ChatTextSizeSetting()));

    expect(_node('Chat text size').value, '100%');
    tester.semantics.increase(find.semantics.byLabel('Chat text size'));
    await tester.pump();
    expect(chatRuntime().prefs.textScale, 1.1);
    expect(_node('Chat text size').value, '110%');
    semantics.dispose();
  });

  test('accessibility help goes first only when the phone needs it', () {
    expect(chatHelpGroupsOf({}).last, ChatHelpGroup.accessibility);
    final needed = chatHelpGroupsOf({ChatNeed.largeText});
    expect(needed.first, ChatHelpGroup.accessibility);
    expect(needed.toSet(), ChatHelpGroup.values.toSet());
    expect(needed, hasLength(ChatHelpGroup.values.length));
  });

  test('help entries that fit the phone come first in their group', () {
    final entries = chatHelpOf(ChatHelpGroup.accessibility, {ChatNeed.largeText});
    expect(entries.first.needs, contains(ChatNeed.largeText));
  });

  test('help entries carry the app name, never the marker', () {
    final app = chatRuntime().platformHost.appName;
    final texts = [
      for (final g in ChatHelpGroup.values)
        for (final e in chatHelpOf(g, const {})) ...[e.title, e.text],
    ];
    expect(texts.where((t) => t.contains('{app}')), isEmpty);
    expect(texts.where((t) => t.contains(app)), isNotEmpty);
  });
}
