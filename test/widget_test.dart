import 'package:flutter_test/flutter_test.dart';
import 'package:sonca_autotune/main.dart';

void main() {
  testWidgets('renders studio workflow controls', (tester) async {
    await tester.pumpWidget(const SoncaAutotuneApp());

    expect(find.text('Sonca Autotune'), findsOneWidget);
    expect(find.text('Download MP3'), findsOneWidget);
    expect(find.text('Record'), findsWidgets);
    expect(find.text('Auto-tune + FX'), findsOneWidget);
  });
}
