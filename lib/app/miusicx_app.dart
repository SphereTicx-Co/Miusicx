import 'package:material_ui/material_ui.dart';

import '../features/library/presentation/library_screen.dart';
import 'theme/app_theme.dart';

class MiusicxApp extends StatelessWidget {
  const MiusicxApp({super.key, this.temporaryLaunch = false});
  final bool temporaryLaunch;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Miusicx',
      debugShowCheckedModeBanner: false,
      theme: miusicxDarkTheme,
      home: LibraryScreen(temporaryLaunch: temporaryLaunch),
    );
  }
}
