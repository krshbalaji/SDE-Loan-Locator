import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:loan_locator_app/main.dart';
import 'package:loan_locator_app/services/firestore_loan_service.dart';

void main() {
  testWidgets('App boots in Demo Mode, signs into Master Dashboard, and switches tabs', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      LoanLocatorApp(
        useFirebase: false,
        repository: InMemoryDemoLoanService(),
      ),
    );
    await tester.pumpAndSettle();

    // Login screen renders Saro Devi Enterprises branding & Sign In
    expect(find.text('Saro Devi Enterprises'), findsOneWidget);
    expect(find.text('Sign In'), findsOneWidget);

    // Enter tester name (min 3 chars) and sign in via default demo password
    await tester.enterText(
      find.widgetWithText(TextField, 'Your Name (Min. 3 characters)'),
      'Balaji',
    );
    await tester.tap(find.text('Sign In'));
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();

    final deployedCapitalFinder = find.text('Deployed Capital');
    final scrollableFinder = find.byType(Scrollable).first;
    if (deployedCapitalFinder.evaluate().isEmpty && scrollableFinder.evaluate().isNotEmpty) {
      await tester.scrollUntilVisible(
        deployedCapitalFinder,
        200,
        scrollable: scrollableFinder,
      );
      await tester.pumpAndSettle();
    }

    // Master Dashboard KPIs render
    expect(deployedCapitalFinder, findsOneWidget);
    expect(find.text('PAR > 30 Days'), findsOneWidget);

    // Navigate to Collections Queue tab
    await tester.tap(find.text('Recovery Queue'));
    await tester.pumpAndSettle();
    expect(find.text('EARLY WARNING'), findsWidgets);

    // Navigate to Loans tab & open Loan 360° file
    await tester.tap(find.text('Loans'));
    await tester.pumpAndSettle();
    expect(find.text('New Loan'), findsOneWidget);
  });
}
