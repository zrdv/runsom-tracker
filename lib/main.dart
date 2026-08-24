import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_controller.dart';
import 'screens/app_shell.dart';
import 'screens/connection_screen.dart';
import 'services/native_bridge.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  final controller = AppController(NativeBridge());
  await controller.initialize();
  runApp(RunsomApp(controller: controller));
}

class RunsomApp extends StatelessWidget {
  const RunsomApp({required this.controller, super.key});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Runsom Tracker',
      debugShowCheckedModeBanner: false,
      theme: buildRunsomTheme(),
      home: AnimatedBuilder(
        animation: controller,
        builder: (context, _) => controller.isConfigured
            ? AppShell(controller: controller)
            : ConnectionScreen(controller: controller),
      ),
    );
  }
}
