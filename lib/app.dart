import 'package:flutter/material.dart';

import 'ui_storage/controller/drim_controller.dart';
import 'ui_storage/screens/home_screen.dart';
import 'ui_storage/screens/onboarding_screen.dart';
import 'ui_storage/theme/drim_theme.dart';

class DrimLinkApp extends StatefulWidget {
  const DrimLinkApp({super.key});

  @override
  State<DrimLinkApp> createState() => _DrimLinkAppState();
}

class _DrimLinkAppState extends State<DrimLinkApp> {
  late final DrimController _controller;

  @override
  void initState() {
    super.initState();
    _controller = DrimController();
    _controller.bootstrap();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DrimLink',
      debugShowCheckedModeBanner: false,
      theme: DrimTheme.dark(),
      home: ListenableBuilder(
        listenable: _controller,
        builder: (context, _) {
          if (_controller.isBootstrapping) {
            return const Scaffold(
              body: Center(
                child: CircularProgressIndicator(
                  color: DrimColors.cyanAccent,
                ),
              ),
            );
          }
          if (!_controller.isOnboarded) {
            return OnboardingScreen(controller: _controller);
          }
          return HomeScreen(controller: _controller);
        },
      ),
    );
  }
}
