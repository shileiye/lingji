import 'package:material_ui/material_ui.dart';

import 'controllers/meeting_controller.dart';
import 'services/update_service.dart';
import 'theme/app_theme.dart';
import 'ui/app_shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const LingjiApp());
}

class LingjiApp extends StatefulWidget {
  const LingjiApp({super.key});

  @override
  State<LingjiApp> createState() => _LingjiAppState();
}

class _LingjiAppState extends State<LingjiApp> {
  late final MeetingController _controller;
  late final UpdateService _updateService;

  @override
  void initState() {
    super.initState();
    _controller = MeetingController();
    _updateService = UpdateService();
    _controller.init();
  }

  @override
  void dispose() {
    _updateService.close();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: '聆记 · 把会议听成文字',
      theme: buildAppTheme(),
      home: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => AppShell(
          controller: _controller,
          updateService: _updateService,
        ),
      ),
    );
  }
}
