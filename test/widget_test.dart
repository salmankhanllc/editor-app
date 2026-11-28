// widget_test.dart — the Beginner Test in automated form (TESTING.md):
// the first screen must immediately show the two big actions a new user
// needs — "Add Video" and "Export Video" — with no confusion.
//
// The screen is a scrolling list and the 9:16 preview box is tall, so the
// test scrolls each target into view before checking it — exactly like a
// user swiping down the screen.

import 'package:editor/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('home screen shows Add Video and Export Video buttons',
      (tester) async {
    await tester.pumpWidget(const EditorApp());
    await tester.pump();

    // At the top: the preview area explains itself in plain words.
    expect(find.textContaining('Your video preview'), findsOneWidget);

    // The one big starting action.
    await tester.scrollUntilVisible(find.text('Add Video'), 300);
    expect(find.text('Add Video'), findsOneWidget);

    // The empty state is explained, not left blank or broken-looking.
    await tester.scrollUntilVisible(find.textContaining('No clips yet'), 300);
    expect(find.textContaining('No clips yet'), findsOneWidget);

    // Size choices, labelled the way beginners say them.
    await tester.scrollUntilVisible(find.text('9:16'), 300);
    expect(find.text('9:16'), findsOneWidget);
    expect(find.text('16:9'), findsOneWidget);

    // Quality choice and the big export action.
    await tester.scrollUntilVisible(find.text('1080p'), 300);
    expect(find.text('1080p'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Export Video'), 300);
    expect(find.text('Export Video'), findsOneWidget);
  });
}
