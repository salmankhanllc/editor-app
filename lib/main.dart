// main.dart — app entry point.
//
// "Editor" (working name — sal will choose the public name later) is a
// simple video editor for beginners: add videos, trim/split/join them on
// a timeline, pick a size, export. Dark CapCut-class theme throughout.

import 'package:material_ui/material_ui.dart';

import 'ui/home_screen.dart';

void main() {
  runApp(const EditorApp());
}

// The root widget: sets the dark theme and shows the one main screen.
class EditorApp extends StatelessWidget {
  const EditorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Editor',
      // Dark professional editor theme: near-black surfaces, one bright
      // green accent for the important actions.
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF2EE6A8),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF0F1115),
      ),
      home: const HomeScreen(),
    );
  }
}
