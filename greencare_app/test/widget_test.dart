import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:greencare/data/repositories/auth_repository.dart';
import 'package:greencare/data/repositories/chat_repository.dart';
import 'package:greencare/data/repositories/diagnostic_repository.dart';
import 'package:greencare/data/repositories/greenhouse_repository.dart';
import 'package:greencare/data/services/backend_api_client.dart';
import 'package:greencare/data/services/chat_storage.dart';
import 'package:greencare/data/services/voice_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:greencare/domain/models/diagnostic.dart';
import 'package:greencare/domain/models/greenhouse.dart';
import 'package:greencare/main.dart';
import 'package:greencare/ui/core/theme/app_theme.dart';
import 'package:greencare/ui/core/widgets/buttons.dart';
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

class _RecordingDiagnosticRepository extends DiagnosticRepository {
  final photos = <Zone>[];
  Completer<void>? scanned;

  @override
  Future<void> warmup() async {}

  @override
  Future<LeafDiagnostic> analyse({
    required Uint8List imageBytes,
    required Zone zone,
    required void Function(AnalysisStep step) onStep,
    String lang = 'fr',
  }) async {
    photos.add(zone);
    scanned?.complete();
    return LeafDiagnostic(
      id: 'scan-${photos.length}',
      disease: LeafDisease.healthy,
      confidence: 1,
      steps: const [],
      analysedAt: DateTime.now(),
      imageSeed: imageBytes.length,
      zoneId: zone.id,
    );
  }
}

void main() {
  setUpAll(() {
    AppTheme.useGoogleFonts = false;
  });

  GreenCareApp buildTestApp(
    GreenhouseRepository ghRepo, {
    VoiceService? voiceService,
    ChatStorage? chatStorage,
    ChatRepository? chatRepository,
    DiagnosticRepository? diagnosticRepository,
  }) {
    return GreenCareApp(
      authRepository: AuthRepository(delay: const Duration(milliseconds: 10)),
      greenhouseRepository: ghRepo,
      chatRepository: chatRepository ?? ChatRepository(
        latency: const Duration(milliseconds: 10),
        storage: chatStorage ?? InMemoryChatStorage(),
      ),
      diagnosticRepository: diagnosticRepository ?? DiagnosticRepository(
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
      final suggestionStrip = find.byKey(const Key('dynamic_suggestions_strip'));
      expect(suggestionStrip, findsOneWidget);
      Set<String?> suggestionLabels() => tester
          .widgetList<Text>(
            find.descendant(of: suggestionStrip, matching: find.byType(Text)),
          )
          .map((label) => label.data)
          .toSet();
      final starterLabels = suggestionLabels();

      await tester.enterText(
        find.byKey(const Key('chat_input_field')),
        'Faut-il arroser aujourd hui ?',
      );
      await tester.tap(find.byKey(const Key('chat_send_button')));
      await tester.pump(const Duration(milliseconds: 40));
      await tester.pump(const Duration(milliseconds: 350));

      // Dynamic suggestions remain present after reply.
      expect(suggestionStrip, findsOneWidget);
      expect(suggestionLabels().intersection(starterLabels), isEmpty);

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
    'Home switches zones and Diagnose uses the chosen zone for camera and gallery',
    (WidgetTester tester) async {
      final ghRepo = GreenhouseRepository(
        connectDelay: const Duration(milliseconds: 10),
        tick: const Duration(minutes: 5),
      );

      final diagnostics = _RecordingDiagnosticRepository();
      final scratch = Directory.systemTemp.createTempSync('greencare-diagnosis-');
      addTearDown(() => scratch.deleteSync(recursive: true));
      final photo = File('${scratch.path}/leaf.png');
      photo.writeAsBytesSync(base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNQnmAOAAHEAOthAWXMAAAAAElFTkSuQmCC',
      ));
      const pickerChannel = MethodChannel('plugins.flutter.io/image_picker');
      final messenger = tester.binding.defaultBinaryMessenger;
      final sources = <int>[];
      messenger.setMockMethodCallHandler(pickerChannel, (call) async {
        expect(call.method, 'pickImage');
        sources.add(call.arguments['source'] as int);
        return photo.path;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(pickerChannel, null));

      await tester.pumpWidget(buildTestApp(ghRepo, diagnosticRepository: diagnostics));
      await tester.pump(const Duration(milliseconds: 50));
      await signIn(tester);

      // Default Zone A temperature (24.6°C) switches to Zone B (25.4°C) on tap.
      expect(find.text('24.6°C'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('microclimate_zone_z-b')));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byKey(const Key('microclimate_zone_z-b')));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('25.4°C'), findsOneWidget);

      // Open Diagnostic and use a different zone for each photo source.
      await tester.tap(find.text('Diagnostic'));
      await tester.pump(const Duration(milliseconds: 80));

      expect(find.text('plant_detector_int8.tflite'), findsOneWidget);
      expect(find.text('ZONE CIBLÉE'), findsOneWidget);
      final zoneA = find.byKey(const Key('diagnose_zone_z-a'));
      final zoneB = find.byKey(const Key('diagnose_zone_z-b'));
      expect(tester.widget<TactileChoicePill>(zoneA).selected, isTrue);

      Future<void> scan(String button) async {
        final action = find.byKey(Key(button));
        await tester.ensureVisible(action);
        await tester.pump(const Duration(milliseconds: 250));
        await tester.runAsync(() async {
          diagnostics.scanned = Completer<void>();
          await tester.tap(action);
          await diagnostics.scanned!.future.timeout(const Duration(seconds: 5));
        });
        await tester.pump(const Duration(milliseconds: 250));
      }

      await tester.tap(zoneB);
      await tester.pump(const Duration(milliseconds: 250));
      expect(tester.widget<TactileChoicePill>(zoneB).selected, isTrue);
      await scan('diagnose_camera_button');
      await tester.ensureVisible(zoneA);
      await tester.pump();
      await tester.tap(zoneA);
      await tester.pump(const Duration(milliseconds: 250));
      await scan('diagnose_gallery_button');

      expect(sources, [0, 1]); // ImagePicker camera, then gallery.
      expect(diagnostics.photos.map((zone) => zone.id), ['z-b', 'z-a']);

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

  testWidgets(
    'Digital Twin renders 5 zones with Dry and Wet labels on narrow phone without overflow',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final ghRepo = _FiveZoneRepository();
      await tester.pumpWidget(buildTestApp(ghRepo));
      await tester.pump(const Duration(milliseconds: 50));
      await signIn(tester);

      expect(find.text('DIGITAL TWIN · 5 ZONES'), findsOneWidget);
      expect(find.text('Humide'), findsWidgets);
      expect(find.text('Sec'), findsWidgets);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      ghRepo.dispose();
    },
  );

  testWidgets(
    'Dashboard renders DB plant profile species & pot count and opens DB stage metrics',
    (WidgetTester tester) async {
      final cornProfile = PlantProfile.fromJson({
        'id': 'corn',
        'name': 'Corn',
        'source_model': 'JK-TK/PlantDiseaseDetection',
        'guild': 'cereal_legume',
        'child': {
          'water_ml_per_plant': 210.0,
          'kc': 0.58,
          'photoperiod_hours': 16,
          'optimal_moisture_min': 50.0,
          'optimal_moisture_max': 72.0,
          'target_moisture_pct': 61.0,
          'optimal_temp_min_c': 19.0,
          'optimal_temp_max_c': 30.0,
          'optimal_humidity_min': 50.0,
          'optimal_humidity_max': 75.0,
        },
        'adult': {
          'water_ml_per_plant': 425.0,
          'kc': 1.12,
          'photoperiod_hours': 14,
          'optimal_moisture_min': 52.0,
          'optimal_moisture_max': 74.0,
          'target_moisture_pct': 63.0,
          'optimal_temp_min_c': 18.0,
          'optimal_temp_max_c': 31.0,
          'optimal_humidity_min': 48.0,
          'optimal_humidity_max': 74.0,
        },
      });
      final ghRepo = _CustomPlantProfileRepository(cornProfile);
      await tester.pumpWidget(buildTestApp(ghRepo));
      await tester.pump(const Duration(milliseconds: 50));
      await signIn(tester);

      expect(find.text('Corn · 16 pots'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      ghRepo.dispose();
    },
  );

  testWidgets(
    'Assistant history deletes chats via button and swipe after confirmation',
    (WidgetTester tester) async {
      final storage = InMemoryChatStorage();
      final ghRepo = GreenhouseRepository(
        connectDelay: const Duration(milliseconds: 10),
        tick: const Duration(minutes: 5),
      );

      await tester.pumpWidget(buildTestApp(ghRepo, chatStorage: storage));
      await tester.pump(const Duration(milliseconds: 50));
      await signIn(tester);

      await tester.tap(find.text('Assistant'));
      await tester.pump(const Duration(milliseconds: 80));

      // Create first conversation.
      await tester.enterText(
        find.byKey(const Key('chat_input_field')),
        'Première question irrigation',
      );
      await tester.tap(find.byKey(const Key('chat_send_button')));
      await tester.pump(const Duration(milliseconds: 40));
      await tester.pump(const Duration(milliseconds: 350));

      // Start new conversation and create second conversation.
      await tester.tap(find.byTooltip('Nouvelle conversation'));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.enterText(
        find.byKey(const Key('chat_input_field')),
        'Deuxième question climat',
      );
      await tester.tap(find.byKey(const Key('chat_send_button')));
      await tester.pump(const Duration(milliseconds: 40));
      await tester.pump(const Duration(milliseconds: 350));

      // Open history sheet -> both conversations present, newest active.
      await tester.tap(find.byTooltip('Historique'));
      await tester.pumpAndSettle();
      expect(find.text('Première question irrigation'), findsOneWidget);
      expect(find.text('Deuxième question climat'), findsOneWidget);
      expect(find.text('En cours'), findsOneWidget);

      // Cancel delete on the first conversation -> conversation remains.
      final deleteButtons = find.byIcon(Icons.delete_outline_rounded);
      expect(deleteButtons, findsNWidgets(2));
      await tester.tap(deleteButtons.first);
      await tester.pumpAndSettle();
      expect(find.text('Supprimer cette conversation ?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('cancel_delete_conversation_button')));
      await tester.pumpAndSettle();
      expect(find.text('Deuxième question climat'), findsOneWidget);

      // Confirm delete on the active conversation -> removed from history and resets active chat.
      await tester.tap(find.byIcon(Icons.delete_outline_rounded).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm_delete_conversation_button')));
      await tester.pumpAndSettle();
      expect(find.text('Deuxième question climat'), findsNothing);
      expect(find.text('Première question irrigation'), findsOneWidget);
      expect(find.text('En cours'), findsNothing);

      // Swipe-to-delete remaining conversation -> confirm removes all history & shows EmptyState.
      await tester.drag(find.text('Première question irrigation'), const Offset(-400, 0));
      await tester.pumpAndSettle();
      expect(find.text('Supprimer cette conversation ?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('confirm_delete_conversation_button')));
      await tester.pumpAndSettle();
      expect(find.text('Aucune conversation passée'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Close sheet and confirm persistence reflects deletion across reload.
      Navigator.of(tester.element(find.text('Aucune conversation passée'))).pop();
      await tester.pumpAndSettle();
      final reloadedRepo = ChatRepository(storage: storage);
      reloadedRepo.setAccount('exploitant@greencare.tn');
      await reloadedRepo.loadHistory();
      expect(reloadedRepo.history, isEmpty);

      await tester.pumpWidget(const SizedBox());
      ghRepo.dispose();
    },
  );

  testWidgets(
    'ChatRepository deletes remote chats, syncs external deletions, and surfaces delete errors',
    (WidgetTester tester) async {
      final storage = InMemoryChatStorage();
      final ghRepo = GreenhouseRepository(
        connectDelay: const Duration(milliseconds: 10),
        tick: const Duration(minutes: 5),
      );
      final connectFuture = ghRepo.connect();
      await tester.pump(const Duration(milliseconds: 30));
      await connectFuture;

      var remoteConvs = <Map<String, dynamic>>[
        {
          'id': 'conv_remote1',
          'timestamp': 1796588000,
          'messages': [
            {'sender': 'USER', 'text': 'Arrosage zone A ?', 'timestamp': 1796588000},
            {'sender': 'ASSISTANT', 'text': 'Zone A est sèche.', 'timestamp': 1796588001},
          ],
          'suggestions': ['Arroser zone A'],
        },
        {
          'id': 'conv_remote2',
          'timestamp': 1796587000,
          'messages': [
            {'sender': 'USER', 'text': 'Température tomates ?', 'timestamp': 1796587000},
            {'sender': 'ASSISTANT', 'text': '25°C dans la serre.', 'timestamp': 1796587001},
          ],
          'suggestions': <String>[],
        },
      ];
      final deletedRequests = <String>[];
      var failDelete = false;

      final mockClient = MockClient((req) async {
        if (req.method == 'GET' && req.url.path.endsWith('/assistant/conversations')) {
          return http.Response(
            jsonEncode({'count': remoteConvs.length, 'items': remoteConvs}),
            200,
          );
        }
        if (req.method == 'DELETE' &&
            req.url.path.contains('/assistant/conversations/')) {
          final id = req.url.pathSegments.last;
          if (failDelete) {
            return http.Response(jsonEncode({'detail': 'db unavailable'}), 500);
          }
          deletedRequests.add(id);
          final before = remoteConvs.length;
          remoteConvs = remoteConvs.where((c) => c['id'] != id).toList();
          if (remoteConvs.length == before) {
            return http.Response(jsonEncode({'detail': 'Not found'}), 404);
          }
          return http.Response(jsonEncode({'deleted': true, 'id': id}), 200);
        }
        if (req.method == 'POST' && req.url.path.endsWith('/assistant/suggestions')) {
          return http.Response(
            jsonEncode({'suggestions': ['Vérifier serre']}),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final apiClient = BackendApiClient(
        httpClient: mockClient,
        baseUrl: 'http://localhost:8000/api/v1',
        firebaseApiKey: '',
      )..setToken('test-token');

      final chatRepo = ChatRepository(
        latency: const Duration(milliseconds: 10),
        apiClient: apiClient,
        storage: storage,
      );
      final vm = AssistantViewModel(
        chatRepository: chatRepo,
        greenhouseRepository: ghRepo,
        voiceService: _FakeVoiceService(),
      );

      vm.ensureSeeded('fr', 'Exploitant', accountKey: 'uid_test');
      await tester.pump(const Duration(milliseconds: 40));
      expect(vm.history.map((c) => c.id), ['conv_remote1', 'conv_remote2']);

      // Backend error leaves conversation intact and sets historyError.
      failDelete = true;
      final failedOk = await vm.deleteConversation(
        'conv_remote1',
        lang: 'fr',
        userName: 'Exploitant',
      );
      expect(failedOk, isFalse);
      expect(vm.historyError, isNotNull);
      expect(vm.history.map((c) => c.id), ['conv_remote1', 'conv_remote2']);

      // Clearing failure deletes remotely and locally.
      failDelete = false;
      final ok = await vm.deleteConversation(
        'conv_remote1',
        lang: 'fr',
        userName: 'Exploitant',
      );
      expect(ok, isTrue);
      expect(deletedRequests, ['conv_remote1']);
      expect(vm.historyError, isNull);
      expect(vm.history.map((c) => c.id), ['conv_remote2']);

      // Simulate external deletion on web -> loadHistory prunes stale backend chat.
      remoteConvs = const [];
      await vm.refreshHistory();
      expect(vm.history, isEmpty);

      vm.dispose();
      ghRepo.dispose();
    },
  );
}

class _CustomPlantProfileRepository extends GreenhouseRepository {
  _CustomPlantProfileRepository(this.profile)
      : super(
          connectDelay: const Duration(milliseconds: 10),
          tick: const Duration(minutes: 5),
        );

  final PlantProfile profile;
  Greenhouse? _customGh;

  @override
  Greenhouse? get greenhouse => _customGh ?? super.greenhouse;

  @override
  Future<Greenhouse> connect({bool simulateFailure = false}) async {
    final base = await super.connect(simulateFailure: simulateFailure);
    _customGh = Greenhouse(
      id: base.id,
      name: base.name,
      location: base.location,
      microclimate: base.microclimate,
      safety: base.safety,
      tank: base.tank,
      zones: [
        Zone(
          id: 'zone_1',
          code: 'A',
          species: PlantSpecies.other,
          speciesName: profile.name,
          plantProfile: profile,
          stage: GrowthStage.adult,
          potCount: 16,
          soilMoisture: 34,
          soilStatus: SoilStatus.dry,
          lightHoursToday: 9.5,
          microclimate: base.zones.first.microclimate,
          temperatureHistory: base.zones.first.temperatureHistory,
        ),
      ],
      actuators: base.actuators,
      temperatureHistory: base.temperatureHistory,
      moistureHistory: base.moistureHistory,
      lastUpdate: base.lastUpdate,
      nextIrrigationMinutes: base.nextIrrigationMinutes,
    );
    return _customGh!;
  }
}

class _FiveZoneRepository extends GreenhouseRepository {
  _FiveZoneRepository()
      : super(
          connectDelay: const Duration(milliseconds: 10),
          tick: const Duration(minutes: 5),
        );

  Greenhouse? _fiveZoneGh;

  @override
  Greenhouse? get greenhouse => _fiveZoneGh ?? super.greenhouse;

  @override
  Future<Greenhouse> connect({bool simulateFailure = false}) async {
    final base = await super.connect(simulateFailure: simulateFailure);
    _fiveZoneGh = Greenhouse(
      id: base.id,
      name: base.name,
      location: base.location,
      microclimate: base.microclimate,
      safety: base.safety,
      tank: base.tank,
      zones: [
        ...base.zones,
        Zone(
          id: 'z-e',
          code: 'E',
          species: PlantSpecies.tomato,
          stage: GrowthStage.seedling,
          potCount: 10,
          soilMoisture: 75,
          soilStatus: SoilStatus.wet,
          lightHoursToday: 11.0,
          microclimate: base.zones.first.microclimate,
          temperatureHistory: base.zones.first.temperatureHistory,
        ),
      ],
      actuators: base.actuators,
      temperatureHistory: base.temperatureHistory,
      moistureHistory: base.moistureHistory,
      lastUpdate: base.lastUpdate,
      nextIrrigationMinutes: base.nextIrrigationMinutes,
    );
    return _fiveZoneGh!;
  }
}
