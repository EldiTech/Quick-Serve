import 'package:material_ui/material_ui.dart';

import '../widgets/paper_backdrop.dart';
import 'about_screen.dart';

/// What QuickServe is, and the app version, as a page of its own. Profile
/// and the Log In screen open it; it used to be a tab.
class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('About QuickServe')),
      body: const Stack(
        children: [
          Positioned.fill(child: PaperBackdrop()),
          AboutScreen(),
        ],
      ),
    );
  }
}
