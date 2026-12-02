import 'package:flutter/material.dart';

import 'app/app.dart';
import 'repositories/mock/mock_repository.dart';
import 'services/logging/redacted_logger.dart';
import 'state/controllers/app_controller.dart';

void main() {
  RedactedLogger.info(DemoLogEvent.appStart);
  final repository = MockAppRepository();
  final controller = AppController(repository: repository);
  runApp(VoidConnectApp(controller: controller));
}
