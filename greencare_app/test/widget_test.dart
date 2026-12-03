import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:greencare/data/repositories/auth_repository.dart';
import 'package:greencare/data/repositories/chat_repository.dart';
import 'package:greencare/data/repositories/diagnostic_repository.dart';
import 'package:greencare/data/repositories/greenhouse_repository.dart';
import 'package:greencare/main.dart';
import 'package:greencare/ui/core/theme/app_theme.dart';

void main() {
  setUpAll(() {
    AppTheme.useGoogleFonts = false;
  });

  GreenCareApp buildTestApp(GreenhouseRepository ghRepo) {
    return GreenCareApp(
      authRepository: AuthRepository(delay: const Duration(milliseconds: 10)),
      greenhouseRepository: ghRepo,
      chatRepository: ChatRepository(latency: const Duration(milliseconds: 10)),
      diagnosticRepository: DiagnosticRepository(
        stepDelay: const Duration(milliseconds: 10),
      ),
    );
  }

  Future<void> signIn(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('login_submit_button')));
    await tester.pump(const Duration(milliseconds: 30));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets(
    'Login renders in French, validates inline errors, switches FR -> EN, and signs in',
    (WidgetTester tester) async {
      final ghRepo = GreenhouseRepository(
        connectDelay: const Duration(milliseconds: 10),
        tick: const Duration(minutes: 5),
      );

      await tester.pumpWidget(buildTestApp(ghRepo));
      await tester.pump(const Duration(milliseconds: 50));

      // Renders in French by default.
      expect(find.text('Connexion à votre serre'), findsOneWidget);

      // Inline validation on empty email & short password.
      await tester.enterText(find.byKey(const Key('login_email_field')), '');
      await tester.enterText(
          find.byKey(const Key('login_password_field')), '123');
      await tester.tap(find.byKey(const Key('login_submit_button')));
      await tester.pump();

      expect(find.text('Saisissez votre adresse e-mail.'), findsOneWidget);
      expect(
        find.text('Le mot de passe doit contenir au moins 6 caractères.'),
        findsOneWidget,
      );

      // Switch language FR -> EN via top-bar toggle.
      await tester.tap(find.text('FR'));
      await tester.pump();
      expect(find.text('Sign in to your greenhouse'), findsOneWidget);
      expect(find.text('EN'), findsOneWidget);

      // Fill valid credentials and sign in.
      await tester.enterText(
        find.byKey(const Key('login_email_field')),
        'yasmine@ferme.tn',
      );
      await tester.enterText(
        find.byKey(const Key('login_password_field')),
        'greencare',
      );
      await signIn(tester);

      expect(find.text('Serre Chott Mariem'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      ghRepo.dispose();
    },
  );

  testWidgets(
    'Dashboard shows telemetry & LED status; Control triggers Water Now with safety countdown',
    (WidgetTester tester) async {
      final ghRepo = GreenhouseRepository(
        connectDelay: const Duration(milliseconds: 10),
        tick: const Duration(minutes: 5),
      );

      await tester.pumpWidget(buildTestApp(ghRepo));
      await tester.pump(const Duration(milliseconds: 50));
      await signIn(tester);

      // Dashboard telemetry and Hardware LED status.
      expect(find.text('Serre Chott Mariem'), findsOneWidget);
      expect(find.text('Attention requise'), findsOneWidget);
      expect(find.text('Tomates · 12 pots'), findsOneWidget);

      // Navigate to Control tab and trigger "Arroser maintenant".
      await tester.tap(find.text('Contrôle'));
      await tester.pump(const Duration(milliseconds: 80));

      await tester.tap(find.byKey(const Key('water_now_button')));
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byKey(const Key('stop_watering_button')), findsOneWidget);
      expect(find.text('30 s'), findsWidgets);

      // Cleanly stop watering before test teardown.
      await tester.ensureVisible(find.byKey(const Key('stop_watering_button')));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byKey(const Key('stop_watering_button')));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('water_now_button')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      ghRepo.dispose();
    },
  );

  testWidgets(
    'Assistant proposes watering action and confirms execution; Alerts lists and acknowledges alerts',
    (WidgetTester tester) async {
      final ghRepo = GreenhouseRepository(
        connectDelay: const Duration(milliseconds: 10),
        tick: const Duration(minutes: 5),
      );

      await tester.pumpWidget(buildTestApp(ghRepo));
      await tester.pump(const Duration(milliseconds: 50));
      await signIn(tester);

      // Open Assistant tab.
      await tester.tap(find.text('Assistant'));
      await tester.pump(const Duration(milliseconds: 80));

      await tester.enterText(
        find.byKey(const Key('chat_input_field')),
        'Faut-il arroser aujourd hui ?',
      );
      await tester.tap(find.byKey(const Key('chat_send_button')));
      await tester.pump(const Duration(milliseconds: 40));
      await tester.pump(const Duration(milliseconds: 350));

      // Collapsible activity indicator shows completion summary and expands on tap.
      expect(find.byKey(const Key('assistant_activity_toggle')), findsOneWidget);
      await tester.tap(find.byKey(const Key('assistant_activity_toggle')));
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.text('Lecture des capteurs de la serre...'), findsOneWidget);
      await tester.tap(find.byKey(const Key('assistant_activity_toggle')));
      await tester.pump(const Duration(milliseconds: 220));

      // Proposed watering action card appears and executes on confirm.
      expect(find.byKey(const Key('confirm_action_button')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('confirm_action_button')));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byKey(const Key('confirm_action_button')));
      await tester.pump(const Duration(milliseconds: 40));

      expect(find.text('Exécutée'), findsOneWidget);
      ghRepo.stopWatering();

      // Open Alerts tab and acknowledge an active alert.
      await tester.tap(find.text('Alertes'));
      await tester.pump(const Duration(milliseconds: 80));

      expect(find.text('Température élevée'), findsOneWidget);
      await tester.ensureVisible(find.text('Acquitter').first);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.text('Acquitter').first);
      await tester.pump(const Duration(milliseconds: 40));

      expect(find.text('Résolue'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
      ghRepo.dispose();
    },
  );

  testWidgets(
    'Home switches microclimate per zone; Diagnose shows TFLite model upfront without zone choice',
    (WidgetTester tester) async {
      final ghRepo = GreenhouseRepository(
        connectDelay: const Duration(milliseconds: 10),
        tick: const Duration(minutes: 5),
      );

      await tester.pumpWidget(buildTestApp(ghRepo));
      await tester.pump(const Duration(milliseconds: 50));
      await signIn(tester);

      // Default Zone A temperature (24.6°C) switches to Zone B (25.4°C) on tap.
      expect(find.text('24.6°C'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('microclimate_zone_z-b')));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byKey(const Key('microclimate_zone_z-b')));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('25.4°C'), findsOneWidget);

      // Open Diagnostic tab: model card upfront, camera & gallery buttons, NO zone selector.
      await tester.tap(find.text('Diagnostic'));
      await tester.pump(const Duration(milliseconds: 80));

      expect(find.text('plant_detector_int8.tflite'), findsOneWidget);
      expect(find.byKey(const Key('diagnose_camera_button')), findsOneWidget);
      expect(find.byKey(const Key('diagnose_gallery_button')), findsOneWidget);
      expect(find.text('Plante liée'), findsNothing);
      expect(find.text('Zone A · Tomates'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      ghRepo.dispose();
    },
  );
}
