import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../domain/models/chat.dart';
import '../../../../domain/models/greenhouse.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../core/icons/phosphor_icons.dart';
import '../../../core/l10n_x.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/motion.dart';
import '../../../core/widgets/primitives.dart';
import '../../auth/view_models/session_view_model.dart';
import '../../dashboard/view_models/greenhouse_view_model.dart';
import '../../settings/view_models/settings_view_model.dart';
import '../view_models/assistant_view_model.dart';

/// AI Agronomist Assistant view (US #29-#32): live sensor-grounded Q&A,
/// inline watering action confirmation, STT/TTS voice UI, and chat history.
class AssistantView extends StatefulWidget {
  const AssistantView({super.key});

  @override
  State<AssistantView> createState() => _AssistantViewState();
}

class _AssistantViewState extends State<AssistantView> {
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final lang = context.read<SettingsViewModel>().locale.languageCode;
    final userName = context.read<SessionViewModel>().user?.firstName ?? 'Yasmine';
    context.read<AssistantViewModel>().ensureSeeded(lang, userName);
  }

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _send(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    final lang = context.read<SettingsViewModel>().locale.languageCode;
    _inputController.clear();
    await context.read<AssistantViewModel>().sendQuestion(trimmed, lang);
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  Future<void> _openHistory(
    BuildContext context,
    AssistantViewModel vm,
    AppLocalizations l10n,
  ) {
    return showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (ctx) {
        final history = vm.history;
        final c = ctx.colors;
        final text = Theme.of(ctx).textTheme;
        return Padding(
          padding: const EdgeInsets.fromLTRB(Gap.page, 0, Gap.page, Gap.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(l10n.history, style: text.headlineSmall)),
                  GhostButton(
                    label: l10n.newConversation,
                    icon: PhosphorIconsRegular.plus,
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      final lang =
                          context.read<SettingsViewModel>().locale.languageCode;
                      final userName =
                          context.read<SessionViewModel>().user?.firstName ??
                              'Yasmine';
                      vm.startNewConversation(lang, userName);
                    },
                  ),
                ],
              ),
              const SizedBox(height: Gap.lg),
              if (history.isEmpty)
                EmptyState(
                  icon: PhosphorIconsRegular.chatCircleDots,
                  title: l10n.noHistoryTitle,
                  body: l10n.noHistoryBody,
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: history.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final conv = history[i];
                      return Pressable(
                        onTap: () {
                          Navigator.of(ctx).pop();
                          vm.openConversation(conv);
                        },
                        borderRadius: BorderRadius.circular(Radii.sm),
                        semanticLabel: conv.title,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: Gap.md),
                          child: Row(
                            children: [
                              Icon(
                                PhosphorIconsRegular.chatCircleDots,
                                size: 18,
                                color: c.accent,
                              ),
                              const SizedBox(width: Gap.md),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      conv.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: text.titleSmall,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${l10n.messagesCount(conv.messages.length)} · ${l10n.relative(conv.startedAt)}',
                                      style: text.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                PhosphorIconsRegular.caretRight,
                                size: 16,
                                color: c.inkFaint,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final vm = context.watch<AssistantViewModel>();
    final gh = context.watch<GreenhouseViewModel>().greenhouse;
    final lang = context.watch<SettingsViewModel>().locale.languageCode;
    final userName = context.watch<SessionViewModel>().user?.firstName ?? 'Yasmine';

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 920),
        child: Column(
          children: [
            // Header + Live Telemetry Context Strip
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Gap.page,
                Gap.lg,
                Gap.page,
                Gap.md,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(l10n.assistantTitle, style: text.headlineMedium),
                            const SizedBox(height: 2),
                            Row(
                              children: [
                                LiveDot(color: c.accent, size: 6),
                                const SizedBox(width: Gap.sm),
                                Flexible(
                                  child: Text(
                                    l10n.assistantSubtitle,
                                    overflow: TextOverflow.ellipsis,
                                    style: text.bodySmall,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: Gap.sm),
                      _HeaderActionButton(
                        icon: PhosphorIconsRegular.clockCounterClockwise,
                        tooltip: l10n.history,
                        onTap: () => _openHistory(context, vm, l10n),
                      ),
                      const SizedBox(width: Gap.xs),
                      _HeaderActionButton(
                        icon: PhosphorIconsRegular.plus,
                        tooltip: l10n.newConversation,
                        onTap: () => vm.startNewConversation(lang, userName),
                      ),
                    ],
                  ),
                  if (gh != null) ...[
                    const SizedBox(height: Gap.sm),
                    _LiveSensorContextBar(gh: gh, l10n: l10n),
                  ],
                ],
              ),
            ),
            const Divider(height: 1),

            // Messages
            Expanded(
              child: ListView.builder(
                controller: _scrollController,
                padding: const EdgeInsets.symmetric(
                  horizontal: Gap.page,
                  vertical: Gap.lg,
                ),
                itemCount: vm.messages.length + (vm.isThinking ? 1 : 0),
                itemBuilder: (context, index) {
                  if (index == vm.messages.length) {
                    return _ThinkingBubble(label: l10n.thinking);
                  }
                  final msg = vm.messages[index];
                  return _MessageBubble(
                    message: msg,
                    isPlaying: vm.playingMessageId == msg.id,
                    onToggleSpeak: () => vm.toggleSpeak(msg.id),
                    onConfirmAction: () {
                      final ok = vm.confirmWateringAction(msg.id);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            ok
                                ? l10n.wateringStarted
                                : l10n.wateringBlockedTank,
                          ),
                        ),
                      );
                    },
                    onCancelAction: () => vm.cancelWateringAction(msg.id),
                  );
                },
              ),
            ),

            // Tactile suggestions strip
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(
                horizontal: Gap.page,
                vertical: Gap.xs,
              ),
              child: Row(
                children: [
                  for (final s in [
                    l10n.suggestion1,
                    l10n.suggestion2,
                    l10n.suggestion3,
                  ]) ...[
                    TactileChoicePill(
                      label: s,
                      dense: true,
                      icon: PhosphorIconsRegular.sparkle,
                      onTap: vm.isThinking ? null : () => _send(s),
                    ),
                    const SizedBox(width: Gap.sm),
                  ],
                ],
              ),
            ),

            // Voice STT indicator
            if (vm.isListening)
              Container(
                margin: const EdgeInsets.fromLTRB(
                  Gap.page,
                  Gap.xs,
                  Gap.page,
                  0,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: Gap.md,
                  vertical: Gap.sm,
                ),
                decoration: BoxDecoration(
                  color: c.accentSoft,
                  borderRadius: BorderRadius.circular(Radii.md),
                  border: Border.all(color: c.accent.withValues(alpha: 0.3)),
                ),
                child: Row(
                  children: [
                    LiveDot(color: c.accent, size: 7),
                    const SizedBox(width: Gap.sm),
                    Icon(
                      PhosphorIconsRegular.waveform,
                      size: 18,
                      color: c.accent,
                    ),
                    const SizedBox(width: Gap.sm),
                    Expanded(
                      child: Text(
                        l10n.listening,
                        style: text.labelMedium!.copyWith(
                          color: c.accent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => vm.toggleListening(lang),
                      child: Text(l10n.stopListening),
                    ),
                  ],
                ),
              ),

            // Floating Bento Composer
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Gap.page,
                Gap.sm,
                Gap.page,
                Gap.md,
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: BorderRadius.circular(Radii.pill),
                  border: Border.all(color: c.hairline),
                  boxShadow: [
                    BoxShadow(
                      color: c.shadow,
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                      spreadRadius: -10,
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Pressable(
                      onTap: () => vm.toggleListening(lang),
                      borderRadius: BorderRadius.circular(Radii.pill),
                      semanticLabel:
                          vm.isListening ? l10n.stopListening : l10n.voiceInput,
                      child: Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: vm.isListening ? c.accent : c.surfaceMuted,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: vm.isListening ? c.accent : c.hairline,
                          ),
                        ),
                        child: Icon(
                          PhosphorIconsRegular.microphone,
                          size: 19,
                          color: vm.isListening ? c.onAccent : c.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: Gap.sm),
                    Expanded(
                      child: TextField(
                        key: const Key('chat_input_field'),
                        controller: _inputController,
                        textInputAction: TextInputAction.send,
                        onSubmitted: _send,
                        decoration: InputDecoration(
                          hintText: l10n.askHint,
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 10,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: Gap.sm),
                    Pressable(
                      key: const Key('chat_send_button'),
                      onTap: vm.isThinking
                          ? null
                          : () => _send(_inputController.text),
                      borderRadius: BorderRadius.circular(Radii.pill),
                      semanticLabel: l10n.send,
                      child: Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: c.accent,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          PhosphorIconsFill.paperPlaneRight,
                          size: 18,
                          color: c.onAccent,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderActionButton extends StatelessWidget {
  const _HeaderActionButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Tooltip(
      message: tooltip,
      child: Pressable(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Radii.md),
        semanticLabel: tooltip,
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(Radii.md),
            border: Border.all(color: c.hairline),
          ),
          child: Icon(icon, size: 18, color: c.ink),
        ),
      ),
    );
  }
}

class _LiveSensorContextBar extends StatelessWidget {
  const _LiveSensorContextBar({required this.gh, required this.l10n});

  final Greenhouse gh;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Wrap(
      spacing: Gap.xs + 2,
      runSpacing: Gap.xs,
      children: [
        _ContextChip(
          icon: PhosphorIconsRegular.thermometerSimple,
          value: '${gh.microclimate.airTemperature.toStringAsFixed(1)}°C',
          color: c.accent,
        ),
        _ContextChip(
          icon: PhosphorIconsRegular.dropHalf,
          value: '${l10n.averageSoilMoisture} ${gh.averageMoisture.round()}%',
          color: c.water,
        ),
        _ContextChip(
          icon: PhosphorIconsRegular.waves,
          value: '${l10n.waterTank} ${gh.tank.percent}%',
          color: gh.tank.isLow ? c.warning : c.inkMuted,
        ),
      ],
    );
  }
}

class _ContextChip extends StatelessWidget {
  const _ContextChip({
    required this.icon,
    required this.value,
    required this.color,
  });

  final IconData icon;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(Radii.pill),
        border: Border.all(color: c.hairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
          Text(
            value,
            style: AppTheme.mono(
              size: 11.5,
              weight: FontWeight.w600,
              color: c.ink,
            ),
          ),
        ],
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.message,
    required this.isPlaying,
    required this.onToggleSpeak,
    required this.onConfirmAction,
    required this.onCancelAction,
  });

  final ChatMessage message;
  final bool isPlaying;
  final VoidCallback onToggleSpeak;
  final VoidCallback onConfirmAction;
  final VoidCallback onCancelAction;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final isUser = message.author == ChatAuthor.user;

    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.md),
      child: Align(
        alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 580),
          child: Column(
            crossAxisAlignment:
                isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(Gap.md + 2),
                decoration: BoxDecoration(
                  color: isUser ? c.accent : c.surface,
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(Radii.lg),
                    topRight: const Radius.circular(Radii.lg),
                    bottomLeft: Radius.circular(isUser ? Radii.lg : 6),
                    bottomRight: Radius.circular(isUser ? 6 : Radii.lg),
                  ),
                  border: isUser ? null : Border.all(color: c.hairline),
                  boxShadow: [
                    BoxShadow(
                      color: isUser
                          ? c.accent.withValues(alpha: 0.2)
                          : c.shadow,
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                      spreadRadius: -8,
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (message.viaVoice) ...[
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            PhosphorIconsRegular.microphone,
                            size: 13,
                            color: isUser
                                ? c.onAccent.withValues(alpha: 0.8)
                                : c.inkMuted,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            l10n.voiceInput,
                            style: text.labelSmall!.copyWith(
                              color: isUser
                                  ? c.onAccent.withValues(alpha: 0.8)
                                  : c.inkMuted,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                    ],
                    Text(
                      message.text,
                      style: text.bodyMedium!.copyWith(
                        color: isUser ? c.onAccent : c.ink,
                      ),
                    ),
                    if (!isUser) ...[
                      const SizedBox(height: Gap.sm),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Pressable(
                          onTap: onToggleSpeak,
                          borderRadius: BorderRadius.circular(Radii.pill),
                          semanticLabel:
                              isPlaying ? l10n.stopPlayback : l10n.playAnswer,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: isPlaying ? c.accentSoft : c.surfaceMuted,
                              borderRadius: BorderRadius.circular(Radii.pill),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  isPlaying
                                      ? PhosphorIconsFill.stop
                                      : PhosphorIconsRegular.speakerHigh,
                                  size: 13,
                                  color: isPlaying ? c.accent : c.inkMuted,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  isPlaying
                                      ? l10n.stopPlayback
                                      : l10n.playAnswer,
                                  style: text.bodySmall!.copyWith(
                                    color: isPlaying ? c.accent : c.inkMuted,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (message.action != null) ...[
                const SizedBox(height: Gap.sm),
                _ProposedActionCard(
                  action: message.action!,
                  onConfirm: onConfirmAction,
                  onCancel: onCancelAction,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ProposedActionCard extends StatelessWidget {
  const _ProposedActionCard({
    required this.action,
    required this.onConfirm,
    required this.onCancel,
  });

  final ProposedWatering action;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return Panel(
      padding: const EdgeInsets.all(Gap.md),
      color: c.surfaceMuted,
      borderColor: c.accent.withValues(alpha: 0.35),
      borderRadius: Radii.lg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(PhosphorIconsFill.drop, size: 16, color: c.accent),
              const SizedBox(width: Gap.sm),
              Expanded(
                child: Text(
                  l10n.proposedAction.toUpperCase(),
                  style: text.labelSmall!.copyWith(color: c.accent),
                ),
              ),
              if (action.state == ActionState.executed)
                StatusPill(
                  label: l10n.actionExecuted,
                  tone: Tone.accent,
                  icon: PhosphorIconsRegular.check,
                  dense: true,
                )
              else if (action.state == ActionState.cancelled)
                StatusPill(
                  label: l10n.actionCancelled,
                  tone: Tone.neutral,
                  icon: PhosphorIconsRegular.x,
                  dense: true,
                ),
            ],
          ),
          const SizedBox(height: Gap.xs),
          Text(
            l10n.actionWaterZone(
              l10n.zoneLabel(action.zoneCode),
              action.seconds,
            ),
            style: text.titleSmall,
          ),
          if (action.state == ActionState.pending) ...[
            const SizedBox(height: Gap.md),
            Row(
              children: [
                Expanded(
                  child: PrimaryButton(
                    key: const Key('confirm_action_button'),
                    label: l10n.confirmExecute,
                    icon: PhosphorIconsRegular.check,
                    onPressed: onConfirm,
                  ),
                ),
                const SizedBox(width: Gap.sm),
                GhostButton(
                  key: const Key('cancel_action_button'),
                  label: l10n.cancel,
                  onPressed: onCancel,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ThinkingBubble extends StatelessWidget {
  const _ThinkingBubble({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(bottom: Gap.md),
        child: Shimmer(
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: Gap.md,
              vertical: Gap.sm,
            ),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(Radii.pill),
              border: Border.all(color: c.hairline),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(PhosphorIconsRegular.sparkle, size: 15, color: c.accent),
                const SizedBox(width: Gap.sm),
                Text(label, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
