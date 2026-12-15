import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

import 'package:frontend/services/auth_service.dart';
import 'package:frontend/widgets/register_screen.dart';

void main() {
  setUp(() {
    Get.reset();
    Get.put(AuthService());
  });

  Future<void> pumpRegister(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      GetMaterialApp(
        theme: ThemeData(),
        home: const RegisterScreen(),
      ),
    );
    await tester.pump();
  }

  testWidgets('renders the registration form', (tester) async {
    await pumpRegister(tester);

    expect(find.text('Crear cuenta'), findsNWidgets(2)); // title + button
    expect(find.text('Nombre de usuario'), findsOneWidget);
    expect(find.text('Correo electrónico'), findsOneWidget);
    expect(find.text('Contraseña'), findsOneWidget);
    expect(find.text('Confirmar contraseña'), findsOneWidget);
    expect(find.text('Ya tienes cuenta? Inicia sesión'), findsOneWidget);
  });

  testWidgets('requires a username before submitting', (tester) async {
    await pumpRegister(tester);

    await tester.tap(find.widgetWithText(FilledButton, 'Crear cuenta'));
    await tester.pump();

    expect(find.text('Ingresa un nombre de usuario'), findsOneWidget);
  });

  testWidgets('rejects mismatched passwords', (tester) async {
    await pumpRegister(tester);

    await tester.enterText(
        find.widgetWithText(TextField, 'Nombre de usuario'), 'hugo');
    await tester.enterText(
        find.widgetWithText(TextField, 'Correo electrónico'), 'hugo@example.com');
    await tester.enterText(
        find.widgetWithText(TextField, 'Contraseña'), 'password123');
    await tester.enterText(
        find.widgetWithText(TextField, 'Confirmar contraseña'), 'password999');

    await tester.tap(find.widgetWithText(FilledButton, 'Crear cuenta'));
    await tester.pump();

    expect(find.text('Las contraseñas no coinciden'), findsOneWidget);
  });
}
