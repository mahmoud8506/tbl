import 'package:flutter/material.dart';

import 'theme.dart';
import 'ui/role_gate.dart';
import 'ui/shell.dart';
import 'ui/student_portal.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // The database is opened by the first screen that needs it, so a slow first
  // run shows the app (with a spinner and, if it fails, the reason) instead of
  // a blank window.
  runApp(const TblApp());
}

class TblApp extends StatelessWidget {
  const TblApp({super.key});

  /// A link like `?role=teacher&page=4` opens the console straight away, which
  /// the desktop shortcut uses.
  Widget _start() {
    final params = Uri.base.queryParameters;
    if (params['role'] == 'teacher') {
      return AppShell(initialIndex: int.tryParse(params['page'] ?? '') ?? 0);
    }
    if (params['role'] == 'student') {
      return StudentJoinPage(autoCode: params['code'], autoNumber: params['no']);
    }
    return const RoleGate();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TBL',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: _start(),
    );
  }
}
