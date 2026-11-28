import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/app_localizations.dart';
import '../../../core/icons/phosphor_icons.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/motion.dart';
import '../../../core/widgets/primitives.dart';
import '../../settings/view_models/settings_view_model.dart';
import '../view_models/session_view_model.dart';

/// Secure login screen (US #8) with AmbientCanvas, Bento telemetry preview,
/// label-above-input form styling, inline validation, and language/theme toggles.
class LoginView extends StatefulWidget {
  const LoginView({super.key});

  @override
  State<LoginView> createState() => _LoginViewState();
}

class _LoginViewState extends State<LoginView> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController(text: 'exploitant@greencare.tn');
  final _passwordController = TextEditingController(text: 'Exploitant2026!');
  bool _obscurePassword = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final session = context.read<SessionViewModel>();
    session.clearError();
    if (!(_formKey.currentState?.validate() ?? false)) return;
    await session.signIn(_emailController.text, _passwordController.text);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final settings = context.watch<SettingsViewModel>();
    final session = context.watch<SessionViewModel>();

    return Scaffold(
      backgroundColor: c.canvas,
      body: AmbientCanvas(
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth > 760;
              return SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: Gap.page,
                  vertical: Gap.lg,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: wide ? 1040 : 480),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _TopUtilityBar(
                          localeCode: settings.locale.languageCode,
                          themeMode: settings.themeMode,
                          onToggleLocale: settings.toggleLocale,
                          onToggleTheme: () => settings.setThemeMode(
                            Theme.of(context).brightness == Brightness.dark
                                ? ThemeMode.light
                                : ThemeMode.dark,
                          ),
                        ),
                        SizedBox(height: wide ? 40 : Gap.xl),
                        if (wide)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 6,
                                child: _EditorialIntro(l10n: l10n),
                              ),
                              const SizedBox(width: Gap.xxl * 1.4),
                              Expanded(
                                flex: 5,
                                child: _LoginFormCard(
                                  formKey: _formKey,
                                  emailController: _emailController,
                                  passwordController: _passwordController,
                                  obscurePassword: _obscurePassword,
                                  busy: session.busy,
                                  authError: session.error,
                                  authErrorDetail: session.errorDetail,
                                  onToggleObscure: () => setState(
                                    () => _obscurePassword = !_obscurePassword,
                                  ),
                                  onSubmit: _submit,
                                  onChanged: session.clearError,
                                ),
                              ),
                            ],
                          )
                        else ...[
                          _EditorialIntro(l10n: l10n),
                          const SizedBox(height: Gap.xl),
                          _LoginFormCard(
                            formKey: _formKey,
                            emailController: _emailController,
                            passwordController: _passwordController,
                            obscurePassword: _obscurePassword,
                            busy: session.busy,
                            authError: session.error,
                            authErrorDetail: session.errorDetail,
                            onToggleObscure: () => setState(
                              () => _obscurePassword = !_obscurePassword,
                            ),
                            onSubmit: _submit,
                            onChanged: session.clearError,
                          ),
                        ],
                        const SizedBox(height: Gap.xl),
                        Text(
                          l10n.mockDataNotice,
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall!
                              .copyWith(color: c.inkFaint),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _TopUtilityBar extends StatelessWidget {
  const _TopUtilityBar({
    required this.localeCode,
    required this.themeMode,
    required this.onToggleLocale,
    required this.onToggleTheme,
  });

  final String localeCode;
  final ThemeMode themeMode;
  final VoidCallback onToggleLocale;
  final VoidCallback onToggleTheme;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: c.accentSoft,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: c.accent.withValues(alpha: 0.25)),
          ),
          child: Icon(PhosphorIconsRegular.plant, size: 19, color: c.accent),
        ),
        const SizedBox(width: Gap.sm),
        Text(
          AppLocalizations.of(context).appName,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const Spacer(),
        Pressable(
          onTap: onToggleLocale,
          borderRadius: BorderRadius.circular(Radii.pill),
          semanticLabel: AppLocalizations.of(context).language,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(Radii.pill),
              border: Border.all(color: c.hairline),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(PhosphorIconsRegular.translate, size: 16, color: c.ink),
                const SizedBox(width: 6),
                Text(
                  localeCode.toUpperCase(),
                  style: AppTheme.mono(
                    size: 12,
                    weight: FontWeight.w600,
                    color: c.ink,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: Gap.sm),
        Pressable(
          onTap: onToggleTheme,
          borderRadius: BorderRadius.circular(Radii.pill),
          semanticLabel: AppLocalizations.of(context).theme,
          child: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: c.surface,
              shape: BoxShape.circle,
              border: Border.all(color: c.hairline),
            ),
            child: Icon(
              isDark ? PhosphorIconsRegular.sun : PhosphorIconsRegular.moon,
              size: 18,
              color: c.ink,
            ),
          ),
        ),
      ],
    );
  }
}

class _EditorialIntro extends StatelessWidget {
  const _EditorialIntro({required this.l10n});
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return StaggeredReveal(
      index: 0,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const StatusPill(
            label: 'ESP32-S3 / MQTT',
            tone: Tone.accent,
            icon: PhosphorIconsRegular.cpu,
          ),
          const SizedBox(height: Gap.lg),
          Text(l10n.loginTitle, style: text.displaySmall),
          const SizedBox(height: Gap.md),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Text(
              l10n.loginSubtitle,
              style: text.bodyLarge!.copyWith(color: c.inkMuted),
            ),
          ),
          const SizedBox(height: Gap.xl),
          // Bento Live Telemetry Preview Card
          Panel(
            padding: const EdgeInsets.all(Gap.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    LiveDot(color: c.accent, size: 6),
                    const SizedBox(width: Gap.sm),
                    Expanded(
                      child: Text(
                        'NODE 01 · DEMO TELEMETRY',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.mono(
                          size: 11,
                          weight: FontWeight.w600,
                          color: c.inkMuted,
                        ),
                      ),
                    ),
                    const SizedBox(width: Gap.sm),
                    Text(
                      '24.6°C',
                      style: AppTheme.mono(
                        size: 16,
                        weight: FontWeight.w700,
                        color: c.accent,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Gap.md),
                Sparkline(
                  values: const [
                    21.4,
                    22.0,
                    22.8,
                    23.5,
                    24.2,
                    24.9,
                    24.4,
                    24.6,
                  ],
                  color: c.accent,
                  height: 44,
                  unit: '°C',
                ),
                const SizedBox(height: Gap.md),
                Wrap(
                  spacing: Gap.xl,
                  runSpacing: Gap.sm,
                  children: [
                    _MiniSpec(
                      icon: PhosphorIconsRegular.thermometerSimple,
                      label: l10n.microclimate,
                    ),
                    _MiniSpec(
                      icon: PhosphorIconsRegular.drop,
                      label: l10n.waterNow,
                    ),
                    _MiniSpec(
                      icon: PhosphorIconsRegular.sparkle,
                      label: l10n.assistantTitle,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniSpec extends StatelessWidget {
  const _MiniSpec({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: c.accent),
        const SizedBox(width: 6),
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall!.copyWith(
                color: c.ink,
                fontWeight: FontWeight.w500,
              ),
        ),
      ],
    );
  }
}

class _LoginFormCard extends StatelessWidget {
  const _LoginFormCard({
    required this.formKey,
    required this.emailController,
    required this.passwordController,
    required this.obscurePassword,
    required this.busy,
    required this.authError,
    this.authErrorDetail,
    required this.onToggleObscure,
    required this.onSubmit,
    required this.onChanged,
  });

  final GlobalKey<FormState> formKey;
  final TextEditingController emailController;
  final TextEditingController passwordController;
  final bool obscurePassword;
  final bool busy;
  final SignInError? authError;
  final String? authErrorDetail;
  final VoidCallback onToggleObscure;
  final VoidCallback onSubmit;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return StaggeredReveal(
      index: 1,
      child: Panel(
        padding: const EdgeInsets.all(Gap.xl),
        child: Form(
          key: formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.emailLabel,
                style: text.labelMedium!.copyWith(color: c.ink),
              ),
              const SizedBox(height: Gap.sm),
              TextFormField(
                key: const Key('login_email_field'),
                controller: emailController,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
                onChanged: (_) => onChanged(),
                decoration: InputDecoration(
                  hintText: l10n.emailHint,
                  helperText: l10n.emailHelper,
                  prefixIcon: Icon(
                    PhosphorIconsRegular.envelope,
                    size: 18,
                    color: c.inkFaint,
                  ),
                ),
                validator: (value) {
                  final v = value?.trim() ?? '';
                  if (v.isEmpty) return l10n.errorEmailRequired;
                  if (!v.contains('@') || !v.contains('.')) {
                    return l10n.errorEmailInvalid;
                  }
                  return null;
                },
              ),
              const SizedBox(height: Gap.lg),
              Text(
                l10n.passwordLabel,
                style: text.labelMedium!.copyWith(color: c.ink),
              ),
              const SizedBox(height: Gap.sm),
              TextFormField(
                key: const Key('login_password_field'),
                controller: passwordController,
                obscureText: obscurePassword,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.password],
                onChanged: (_) => onChanged(),
                onFieldSubmitted: (_) => onSubmit(),
                decoration: InputDecoration(
                  hintText: l10n.passwordHint,
                  prefixIcon: Icon(
                    PhosphorIconsRegular.lock,
                    size: 18,
                    color: c.inkFaint,
                  ),
                  suffixIcon: IconButton(
                    tooltip:
                        obscurePassword ? l10n.showPassword : l10n.hidePassword,
                    onPressed: onToggleObscure,
                    icon: Icon(
                      obscurePassword
                          ? PhosphorIconsRegular.eye
                          : PhosphorIconsRegular.eyeSlash,
                      size: 18,
                      color: c.inkMuted,
                    ),
                  ),
                ),
                validator: (value) {
                  final v = value ?? '';
                  if (v.isEmpty) return l10n.errorPasswordRequired;
                  if (v.length < 6) return l10n.errorPasswordShort;
                  return null;
                },
              ),
              if (authError != null) ...[
                const SizedBox(height: Gap.md),
                Container(
                  padding: const EdgeInsets.all(Gap.md),
                  decoration: BoxDecoration(
                    color: c.criticalSoft,
                    borderRadius: BorderRadius.circular(Radii.sm),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        PhosphorIconsRegular.warningOctagon,
                        size: 18,
                        color: c.critical,
                      ),
                      const SizedBox(width: Gap.sm),
                      Expanded(
                        child: Text(
                          authError == SignInError.networkUnreachable
                              ? (authErrorDetail ?? 'Cannot reach backend server.')
                              : l10n.errorInvalidCredentials,
                          style: text.bodySmall!.copyWith(color: c.critical),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: Gap.xl),
              PrimaryButton(
                key: const Key('login_submit_button'),
                label: busy ? l10n.signingIn : l10n.signIn,
                icon: PhosphorIconsRegular.arrowRight,
                busy: busy,
                onPressed: onSubmit,
              ),
              const SizedBox(height: Gap.md),
              Text(
                l10n.demoCredentialsHint,
                style: text.bodySmall!.copyWith(color: c.inkFaint),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
