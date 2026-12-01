import 'package:flutter/material.dart';

import '../state/controllers/app_controller.dart';
import 'navigation/app_shell.dart';

/// Gate 1 application root. The controller is created once and injected into
/// every screen; no screen owns financial state.
class VoidConnectApp extends StatelessWidget {
  const VoidConnectApp({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) => AppShell(controller: controller);
}
