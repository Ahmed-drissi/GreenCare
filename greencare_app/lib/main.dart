import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import 'data/repositories/auth_repository.dart';
import 'data/repositories/chat_repository.dart';
import 'data/repositories/diagnostic_repository.dart';
import 'data/repositories/greenhouse_repository.dart';
import 'data/services/backend_api_client.dart';
import 'data/services/voice_service.dart';
import 'l10n/app_localizations.dart';
import 'ui/core/routing/app_router.dart';
import 'ui/core/theme/app_theme.dart';
import 'ui/features/assistant/view_models/assistant_view_model.dart';
import 'ui/features/auth/view_models/session_view_model.dart';
import 'ui/features/dashboard/view_models/greenhouse_view_model.dart';
import 'ui/features/diagnostic/view_models/diagnostic_view_model.dart';
import 'ui/features/settings/view_models/settings_view_model.dart';

void main() {
  usePathUrlStrategy();
  runApp(const GreenCareApp());
}

class GreenCareApp extends StatefulWidget {
  const GreenCareApp({
    super.key,
    this.authRepository,
    this.greenhouseRepository,
    this.chatRepository,
    this.diagnosticRepository,
    this.voiceService,
    this.initialLocale = const Locale('fr'),
  });

  final AuthRepository? authRepository;
  final GreenhouseRepository? greenhouseRepository;
  final ChatRepository? chatRepository;
  final DiagnosticRepository? diagnosticRepository;
  final VoiceService? voiceService;
  final Locale initialLocale;

  @override
  State<GreenCareApp> createState() => _GreenCareAppState();
}

class _GreenCareAppState extends State<GreenCareApp> {
  late final BackendApiClient _apiClient = BackendApiClient();
  late final AuthRepository _authRepo =
      widget.authRepository ?? AuthRepository(apiClient: _apiClient);
  late final GreenhouseRepository _ghRepo =
      widget.greenhouseRepository ??
          GreenhouseRepository(apiClient: _apiClient);
  late final ChatRepository _chatRepo =
      widget.chatRepository ?? ChatRepository(apiClient: _apiClient);
  late final DiagnosticRepository _diagRepo =
      widget.diagnosticRepository ??
          DiagnosticRepository(apiClient: _apiClient);

  late final SettingsViewModel _settingsVm =
      SettingsViewModel(locale: widget.initialLocale);
  late final SessionViewModel _sessionVm =
      SessionViewModel(authRepository: _authRepo);
  late final GreenhouseViewModel _ghVm =
      GreenhouseViewModel(repository: _ghRepo);
  late final AssistantViewModel _assistantVm = AssistantViewModel(
    chatRepository: _chatRepo,
    greenhouseRepository: _ghRepo,
    voiceService: widget.voiceService,
  );
  late final DiagnosticViewModel _diagnosticVm = DiagnosticViewModel(
    diagnosticRepository: _diagRepo,
    greenhouseRepository: _ghRepo,
  );
  late final GoRouter _router = createAppRouter(_sessionVm);

  @override
  void initState() {
    super.initState();
    _sessionVm.addListener(_onSessionChanged);
  }

  void _onSessionChanged() {
    if (!_sessionVm.isSignedIn) {
      _assistantVm.clearForSignOut();
    }
  }

  @override
  void dispose() {
    _sessionVm.removeListener(_onSessionChanged);
    _router.dispose();
    _diagnosticVm.dispose();
    _assistantVm.dispose();
    _ghVm.dispose();
    _sessionVm.dispose();
    _settingsVm.dispose();
    if (widget.greenhouseRepository == null) {
      _ghRepo.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: _settingsVm),
        ChangeNotifierProvider.value(value: _sessionVm),
        ChangeNotifierProvider.value(value: _ghVm),
        ChangeNotifierProvider.value(value: _assistantVm),
        ChangeNotifierProvider.value(value: _diagnosticVm),
      ],
      child: ListenableBuilder(
        listenable: _settingsVm,
        builder: (context, _) => MaterialApp.router(
          debugShowCheckedModeBanner: false,
          onGenerateTitle: (context) => AppLocalizations.of(context).appName,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: _settingsVm.themeMode,
          locale: _settingsVm.locale,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: SettingsViewModel.supportedLocales,
          routerConfig: _router,
        ),
      ),
    );
  }
}
