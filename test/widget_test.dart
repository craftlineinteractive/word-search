import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:word_search/main.dart';
import 'package:word_search/screens/splash_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('WordPuzzleApp smoke test renders SplashScreen', (WidgetTester tester) async {
    // Build our app and trigger an initial frame.
    await tester.pumpWidget(const WordPuzzleApp());
    await tester.pump();

    // Verify that SplashScreen and game title render immediately on splash
    expect(find.byType(SplashScreen), findsOneWidget);
    expect(find.text('WORD SEARCH'), findsWidgets);
    expect(find.text('ENCHANTED WORLDS'), findsOneWidget);
  });
}

