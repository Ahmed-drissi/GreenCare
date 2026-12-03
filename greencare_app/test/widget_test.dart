import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:greencare/data/repositories/auth_repository.dart';
import 'package:greencare/data/repositories/chat_repository.dart';
import 'package:greencare/data/repositories/diagnostic_repository.dart';
import 'package:greencare/data/repositories/greenhouse_repository.dart';
import 'package:greencare/data/services/chat_storage.dart';
import 'package:greencare/data/services/voice_service.dart';
import 'package:greencare/main.dart';
import 'package:greencare/ui/core/theme/app_theme.dart';
import 'package:greencare/ui/core/widgets/markdown_text.dart';
import 'package:greencare/ui/features/assistant/view_models/assistant_view_model.dart';

class _FakeVoiceService implements VoiceService {
  String? spokenText;
  String? spokenLang;
  void Function()? _onComplete;
  void Function(String text, bool isFinal)? _onResult;
  bool stoppedSpeaking = false;

  @override
  Future<bool> startListening({
    required String lang,
    required void Function(String text, bool isFinal) onResult,
    required void Function() onDone,
    void Function(String message)? onError,
  }) async {
    _onResult = onResult;
    onResult('État des tomates', false);
    return true;
  }

  void emitFinal(String text) {
    _onResult?.call(text, true);
  }

  @override
  Future<void> stopListening() async {}

  @override
  Future<void> speak(
    String text, {
    required String lang,
    required void Function() onComplete,
  }) async {
    spokenText = text;
    spokenLang = lang;
    _onComplete = onComplete;
  }

  void completeSpeak() {
    _onComplete?.call();
  }

  @override
  Future<void> stopSpeaking() async {
    stoppedSpeaking = true;
    _onComplete = null;
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  setUpAll(() {
    AppTheme.useGoogleFonts = false;
  });

  GreenCareApp buildTestApp(
    GreenhouseRepository ghRepo, {
    VoiceService? voiceService,
    ChatStorage? chatStorage,
  }) {
    return GreenCareApp(
      authRepository: AuthRepository(delay: const Duration(milliseconds: 10)),
      greenhouseRepository: ghRepo,
      chatRepository: ChatRepository(
        latency: const Duration(milliseconds: 10),
        storage: chatStorage ?? InMemoryChatStorage(),
      ),
      diagnosticRepository: DiagnosticRepository(
        stepDelay: const Duration(milliseconds: 10),
      ),
      voiceService: voiceService ?? _FakeVoiceService(),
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
      await tester.pump(const Duration(milliseconds: 50));

      // Fresh chat dynamically loads telemetry-grounded starter suggestions.
      expect(find.byKey(const Key('dynamic_suggestions_strip')), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('chat_input_field')),
        'Faut-il arroser aujourd hui ?',
      );
      await tester.tap(find.byKey(const Key('chat_send_button')));
      await tester.pump(const Duration(milliseconds: 40));
      await tester.pump(const Duration(milliseconds: 350));

      // Dynamic suggestions remain present after reply.
      expect(find.byKey(const Key('dynamic_suggestions_strip')), findsOneWidget);

      // Collapsible activity indicator shows completion summary and expands on tap.
      expect(find.byKey(const Key('assistant_activity_toggle')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('assistant_activity_toggle')));
      await tester.pump(const Duration(milliseconds: 50));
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

  testWidgets(
    'Assistant supports live STT transcript submission and TTS playback toggle',
    (WidgetTester tester) async {
      final ghRepo = GreenhouseRepository(
        connectDelay: const Duration(milliseconds: 10),
        tick: const Duration(minutes: 5),
      );
      final fakeVoice = _FakeVoiceService();

      await tester.pumpWidget(buildTestApp(ghRepo, voiceService: fakeVoice));
      await tester.pump(const Duration(milliseconds: 50));
      await signIn(tester);

      await tester.tap(find.text('Assistant'));
      await tester.pump(const Duration(milliseconds: 80));

      // Start STT listening and verify partial live transcript renders.
      await tester.tap(find.byKey(const Key('voice_mic_button')));
      await tester.pump(const Duration(milliseconds: 30));
      expect(find.text('État des tomates'), findsOneWidget);

      // Finalize STT result -> submits voice question and streams assistant reply.
      fakeVoice.emitFinal('Faut-il arroser aujourd hui ?');
      await tester.pump(const Duration(milliseconds: 40));
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('Faut-il arroser aujourd hui ?'), findsOneWidget);

      // Trigger TTS playback on the assistant reply and verify toggle state.
      await tester.ensureVisible(find.text('Lire à voix haute').last);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.text('Lire à voix haute').last);
      await tester.pump(const Duration(milliseconds: 30));

      expect(fakeVoice.spokenText, isNotNull);
      expect(fakeVoice.spokenLang, 'fr');
      expect(find.text('Arrêter la lecture'), findsOneWidget);

      fakeVoice.completeSpeak();
      await tester.pump(const Duration(milliseconds: 30));
      expect(find.text('Arrêter la lecture'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      ghRepo.dispose();
    },
  );

  testWidgets(
    'MarkdownText renders headings, bold, lists, code, and tables without raw delimiters',
    (WidgetTester tester) async {
      const sample = '''
## État des zones

**Zone A** est à `62%` d'humidité.

- Vérifier `zone_2`
- Activer la *ventilation*

| Zone | Humidité |
| --- | --- |
| Zone A | 62% |
| Zone B | 34% |
''';

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(
            body: SingleChildScrollView(
              padding: EdgeInsets.all(16),
              child: MarkdownText(
                data: sample,
                style: TextStyle(fontSize: 14, color: Colors.black),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('État des zones'), findsOneWidget);
      expect(find.textContaining('**'), findsNothing);
      expect(find.textContaining('Zone A est à'), findsOneWidget);
      expect(find.textContaining('Vérifier'), findsOneWidget);
      expect(find.byType(Table), findsOneWidget);
      expect(find.text('34%'), findsOneWidget);
    },
  );

  testWidgets(
    'Chat history has no static seed and persists conversations across repository reloads',
    (WidgetTester tester) async {
      final sharedStorage = InMemoryChatStorage();
      final ghRepo = GreenhouseRepository(
        connectDelay: const Duration(milliseconds: 10),
        tick: const Duration(minutes: 5),
      );

      await tester.pumpWidget(
        buildTestApp(ghRepo, chatStorage: sharedStorage),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await signIn(tester);

      await tester.tap(find.text('Assistant'));
      await tester.pump(const Duration(milliseconds: 80));

      // Open history sheet before sending any chat -> should be empty (no static mock).
      await tester.tap(find.byTooltip('Historique'));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Feuilles jaunes sur les tomates'), findsNothing);
      expect(find.text('Photopériode du basilic'), findsNothing);
      expect(find.text('Aucune conversation passée'), findsOneWidget);
      await tester.ensureVisible(find.text('Nouvelle conversation'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.text('Nouvelle conversation'));
      await tester.pump(const Duration(milliseconds: 350));

      // Send a question so it gets archived and persisted.
      await tester.enterText(
        find.byKey(const Key('chat_input_field')),
        'État des tomates ?',
      );
      await tester.tap(find.byKey(const Key('chat_send_button')));
      await tester.pump(const Duration(milliseconds: 40));
      await tester.pump(const Duration(milliseconds: 350));

      // Reload into a brand new ChatRepository backed by the same storage and account.
      final reloadedRepo = ChatRepository(storage: sharedStorage);
      reloadedRepo.setAccount('exploitant@greencare.tn');
      await reloadedRepo.loadHistory();
      expect(reloadedRepo.history.length, 1);
      expect(reloadedRepo.history.first.title, 'État des tomates ?');
      expect(reloadedRepo.history.first.messages.length, greaterThanOrEqualTo(2));
      expect(reloadedRepo.history.first.suggestions, isNotEmpty);

      await tester.pumpWidget(const SizedBox());
      ghRepo.dispose();
    },
  );

  testWidgets(
    'Assistant isolates persisted chat history and messages across accounts',
    (WidgetTester tester) async {
      final storage = InMemoryChatStorage();
      final ghRepo = GreenhouseRepository(
        connectDelay: const Duration(milliseconds: 10),
        tick: const Duration(minutes: 5),
      );
      final connectFuture = ghRepo.connect();
      await tester.pump(const Duration(milliseconds: 30));
      await connectFuture;

      final chatRepo = ChatRepository(
        latency: const Duration(milliseconds: 10),
        storage: storage,
      );
      final vm = AssistantViewModel(
        chatRepository: chatRepo,
        greenhouseRepository: ghRepo,
        voiceService: _FakeVoiceService(),
      );

      // Account A sends a message -> archived under user_a.
      vm.ensureSeeded('fr', 'Alice', accountKey: 'user_a');
      await tester.pump(const Duration(milliseconds: 30));
      final sendFuture = vm.sendQuestion('Question pour Alice', 'fr');
      await tester.pump(const Duration(milliseconds: 50));
      await sendFuture;
      expect(vm.history.length, 1);
      expect(vm.history.first.title, 'Question pour Alice');

      // Switch to Account B -> active messages reset and Account A history disappears.
      vm.ensureSeeded('fr', 'Bob', accountKey: 'user_b');
      await tester.pump(const Duration(milliseconds: 30));
      expect(vm.history, isEmpty);
      expect(vm.messages.length, 1);
      expect(vm.messages.first.text, contains('Bob'));

      // Switch back to Account A -> Account A's persisted chat history is restored.
      vm.ensureSeeded('fr', 'Alice', accountKey: 'user_a');
      await tester.pump(const Duration(milliseconds: 30));
      expect(vm.history.length, 1);
      expect(vm.history.first.title, 'Question pour Alice');

      vm.dispose();
      ghRepo.dispose();
    },
  );
}
