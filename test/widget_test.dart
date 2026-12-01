import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:void_connect/app/app.dart';
import 'package:void_connect/domain/enums/enums.dart';
import 'package:void_connect/repositories/mock/mock_repository.dart';
import 'package:void_connect/state/controllers/app_controller.dart';

AppController makeController() =>
    AppController(repository: MockAppRepository());

Future<void> pumpApp(WidgetTester tester, AppController controller) async {
  tester.view.physicalSize = const Size(1200, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(VoidConnectApp(controller: controller));
  await tester.pumpAndSettle();
}

Future<void> tapText(WidgetTester tester, String text) async {
  final finder = find.text(text).first;
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('five-tab navigation and persistent demo notice render', (
    tester,
  ) async {
    await pumpApp(tester, makeController());
    for (final label in [
      'Home',
      'Explore',
      'Membership',
      'Activity',
      'Profile',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.textContaining('transactions are simulated'), findsOneWidget);
  });

  testWidgets('membership screen explains Jordan expired perk rejection', (
    tester,
  ) async {
    final controller = makeController();
    await controller.switchMember('mem-jordan');
    await pumpApp(tester, controller);
    await tapText(tester, 'Membership');
    expect(find.text('EXPIRED'), findsWidgets);
    expect(find.textContaining('membership not active'), findsOneWidget);
    expect(find.textContaining('VC-000130'), findsWidgets);
  });

  testWidgets('Explore filtering removes non-matching approved partners', (
    tester,
  ) async {
    await pumpApp(tester, makeController());
    await tapText(tester, 'Explore');
    await tester.enterText(find.byType(TextField).first, 'Northstar');
    await tester.pumpAndSettle();
    expect(find.text('Northstar Studio'), findsOneWidget);
    expect(find.text('Kanso Coffee House'), findsNothing);
  });

  testWidgets('Explore empty state explains next action', (tester) async {
    await pumpApp(tester, makeController());
    await tapText(tester, 'Explore');
    await tester.enterText(find.byType(TextField).first, 'does-not-exist');
    await tester.pumpAndSettle();
    expect(find.textContaining('No approved partners match'), findsOneWidget);
  });

  testWidgets(
    'cart and checkout produce a simulated receipt with a money disclaimer',
    (tester) async {
      await pumpApp(tester, makeController());
      await tapText(tester, 'Explore');
      await tapText(tester, 'Kanso Coffee House');
      await tapText(tester, 'Add');
      await tapText(tester, 'Review cart & checkout');
      expect(find.text('Cart & checkout'), findsOneWidget);
      await tapText(tester, 'Capture simulated payment');
      expect(find.text('SIMULATED RECEIPT'), findsOneWidget);
      expect(find.text('No real money was transferred.'), findsOneWidget);
    },
  );

  testWidgets('partner workspace access and business switching work', (
    tester,
  ) async {
    final controller = makeController();
    await controller.switchRole(DemoRole.partner);
    await pumpApp(tester, controller);
    expect(find.text('Partner workspace'), findsOneWidget);
    expect(
      find.textContaining('Operating as Kanso Coffee House'),
      findsOneWidget,
    );
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Northstar Studio').last);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Operating as Northstar Studio'),
      findsOneWidget,
    );
  });

  testWidgets('Mode 1 and Mode 2 Quick Charge show simulated payment notices', (
    tester,
  ) async {
    final controller = makeController();
    await controller.switchRole(DemoRole.partner);
    await pumpApp(tester, controller);
    await tapText(tester, 'Quick Charge');
    expect(find.text('Quick Charge'), findsWidgets);
    await tapText(tester, 'Mode 1 · Split');
    await tapText(tester, 'Capture simulated payment');
    expect(find.text('SIMULATED RECEIPT'), findsOneWidget);
    expect(
      find.textContaining('Success means the demo record was created'),
      findsOneWidget,
    );
    await tapText(tester, 'Close');
    await tapText(tester, 'Mode 2 · Direct');
    await tapText(tester, 'Capture simulated payment');
    expect(find.text('MODE 2 DIRECT'), findsOneWidget);
  });

  testWidgets('admin inspection screens expose separated finance metrics', (
    tester,
  ) async {
    final controller = makeController();
    await controller.switchRole(DemoRole.admin);
    await pumpApp(tester, controller);
    expect(find.text('Void Admin · inspection'), findsOneWidget);
    expect(find.text('GROSS RECEIVABLES'), findsOneWidget);
    expect(find.text('OPEN MERCHANT CREDITS'), findsOneWidget);
    expect(find.text('COMMISSION REVERSED'), findsOneWidget);
  });

  testWidgets(
    'demo role switcher is visibly separated from real authorization',
    (tester) async {
      await pumpApp(tester, makeController());
      expect(
        find.byTooltip('Demo role switcher (not authorization)'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Role switching is a demo navigation aid'),
        findsNothing,
      );
    },
  );
}
