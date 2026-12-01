import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:void_connect/app/app.dart';
import 'package:void_connect/domain/enums/enums.dart';
import 'package:void_connect/repositories/mock/mock_repository.dart';
import 'package:void_connect/state/controllers/app_controller.dart';

/// Device-dependent journeys. These are kept in the repository even when no
/// Android emulator/device is available in the current environment.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<AppController> pumpApp(WidgetTester tester) async {
    final controller = AppController(repository: MockAppRepository());
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(VoidConnectApp(controller: controller));
    await tester.pumpAndSettle();
    return controller;
  }

  Future<void> tap(WidgetTester tester, String text) async {
    final finder = find.text(text).first;
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('member cart checkout records a simulated receipt', (
    tester,
  ) async {
    await pumpApp(tester);
    await tap(tester, 'Explore');
    await tap(tester, 'Kanso Coffee House');
    await tap(tester, 'Add');
    await tap(tester, 'Review cart & checkout');
    await tap(tester, 'Capture simulated payment');
    expect(find.text('SIMULATED RECEIPT'), findsOneWidget);
    expect(find.text('No real money was transferred.'), findsOneWidget);
    await tap(tester, 'Close');
  });

  testWidgets('partner Quick Charge supports both payment modes', (
    tester,
  ) async {
    final controller = await pumpApp(tester);
    await controller.switchRole(DemoRole.partner);
    await tester.pumpAndSettle();
    await tap(tester, 'Quick Charge');
    await tap(tester, 'Mode 1 · Split');
    await tap(tester, 'Capture simulated payment');
    expect(find.text('SIMULATED RECEIPT'), findsOneWidget);
    await tap(tester, 'Close');
    await tap(tester, 'Mode 2 · Direct');
    await tap(tester, 'Capture simulated payment');
    expect(find.text('MODE 2 DIRECT'), findsOneWidget);
    await tap(tester, 'Close');
  });

  testWidgets('admin inspection shows receivables and journal counts', (
    tester,
  ) async {
    final controller = await pumpApp(tester);
    await controller.switchRole(DemoRole.admin);
    await tester.pumpAndSettle();
    expect(find.text('Void Admin · inspection'), findsOneWidget);
    expect(find.text('GROSS RECEIVABLES'), findsOneWidget);
    expect(find.text('OPEN MERCHANT CREDITS'), findsOneWidget);
    expect(find.textContaining('SIMULATED_DEMO_ONLY'), findsWidgets);
  });
}
