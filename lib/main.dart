import 'package:flutter/material.dart';

import 'db.dart';
import 'theme.dart';
import 'ui/role_gate.dart';
import 'ui/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Db.upgrade();
  } catch (_) {}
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
