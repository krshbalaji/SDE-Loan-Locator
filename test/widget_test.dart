import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:loan_locator_app/main.dart';
import 'package:loan_locator_app/services/firestore_loan_service.dart';

void main() {
  testWidgets('Rejects numeric or invalid name before entering demo', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      LoanLocatorApp(
        useFirebase: false,
        repository: InMemoryDemoLoanService(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Your Name (Min. 3 letters)'),
      '12345',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Password / Passkey'),
      'sde-ceo-965',
    );
    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();

    expect(
      find.text('Name should contain letters only (no numbers or symbols)'),
      findsOneWidget,
    );
    expect(find.text('Deployed Capital'), findsNothing);
  });

  testWidgets('CEO passkey opens Master Dashboard and switches tabs', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      LoanLocatorApp(
        useFirebase: false,
        repository: InMemoryDemoLoanService(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Saro Devi Enterprises'), findsOneWidget);
    expect(find.text('Sign In'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Your Name (Min. 3 letters)'),
      'Balaji',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Password / Passkey'),
      'sde-ceo-965',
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

    expect(deployedCapitalFinder, findsOneWidget);
    expect(find.text('PAR > 30 Days'), findsOneWidget);

    await tester.tap(find.text('Recovery Queue'));
    await tester.pumpAndSettle();
    expect(find.text('EARLY WARNING'), findsWidgets);

    await tester.tap(find.text('Loans'));
    await tester.pumpAndSettle();
    expect(find.text('New Loan'), findsOneWidget);
  });

  testWidgets('Agent passkey opens isolated Agent workspace without CEO dashboard', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      LoanLocatorApp(
        useFirebase: false,
        repository: InMemoryDemoLoanService(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Your Name (Min. 3 letters)'),
      'Karthik',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Password / Passkey'),
      'sde-ag-135',
    );
    await tester.tap(find.text('Sign In'));
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();

    expect(find.text('Deployed Capital'), findsNothing);
    expect(find.text('PAR > 30 Days'), findsNothing);
  });
}

