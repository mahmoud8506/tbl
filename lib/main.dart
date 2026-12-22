import 'package:flutter/material.dart';

import 'db.dart';
import 'theme.dart';
import 'ui/role_gate.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Db.upgrade();
  } catch (_) {}
  runApp(const TblApp());
}

class TblApp extends StatelessWidget {
  const TblApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TBL',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: const RoleGate(),
    );
  }
}
