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
import '../../../core/widgets/markdown_text.dart';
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
  int _lastMsgCount = 0;
  int _lastMsgTextLen = 0;
  String _lastActivityLabel = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final lang = context.read<SettingsViewModel>().locale.languageCode;
    final user = context.read<SessionViewModel>().user;
    final userName = user?.firstName ?? 'Yasmine';
    final accountKey = user == null
        ? 'default'
        : (user.uid.isNotEmpty ? user.uid : user.email);
    context
        .read<AssistantViewModel>()
        .ensureSeeded(lang, userName, accountKey: accountKey);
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

  Future<bool?> _confirmDeleteDialog(
    BuildContext dialogContext,
    Conversation conv,
    AppLocalizations l10n,
  ) {
    final c = dialogContext.colors;
    final text = Theme.of(dialogContext).textTheme;
    return showDialog<bool>(
      context: dialogContext,
      builder: (dCtx) => AlertDialog(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.lg),
          side: BorderSide(color: c.hairline),
        ),
        title: Text(
          l10n.deleteConversationConfirmTitle,
          style: text.titleLarge,
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              conv.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: text.titleSmall!.copyWith(color: c.ink),
            ),
            const SizedBox(height: Gap.xs),
            Text(
              l10n.deleteConversationConfirmBody,
              style: text.bodyMedium,
            ),
          ],
        ),
        actions: [
          TextButton(
            key: const Key('cancel_delete_conversation_button'),
            onPressed: () => Navigator.of(dCtx).pop(false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            key: const Key('confirm_delete_conversation_button'),
            style: TextButton.styleFrom(
              foregroundColor: c.critical,
              backgroundColor: c.criticalSoft,
            ),
            onPressed: () => Navigator.of(dCtx).pop(true),
            child: Text(l10n.deleteAction),
          ),
        ],
      ),
    );
  }

  Future<bool> _deleteWithConfirmation(
    BuildContext sheetContext,
    AssistantViewModel vm,
    Conversation conv,
    AppLocalizations l10n,
    String lang,
    String userName,
  ) async {
    final confirmed = await _confirmDeleteDialog(sheetContext, conv, l10n);
    if (confirmed != true) return false;
    return vm.deleteConversation(
      conv.id,
      lang: lang,
      userName: userName,
      errorMessage: l10n.deleteConversationError,
    );
  }

  Future<void> _openHistory(
    BuildContext context,
    AssistantViewModel vm,
    AppLocalizations l10n,
  ) {
    final lang = context.read<SettingsViewModel>().locale.languageCode;
    final userName =
        context.read<SessionViewModel>().user?.firstName ?? 'Yasmine';
    vm.clearHistoryError();
    vm.refreshHistory();
    return showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (ctx) {
        final c = ctx.colors;
        final text = Theme.of(ctx).textTheme;
        return ListenableBuilder(
          listenable: vm,
          builder: (ctx, _) {
            final history = vm.history;
            final err = vm.historyError;
            return Padding(
              padding: const EdgeInsets.fromLTRB(Gap.page, 0, Gap.page, Gap.xl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(l10n.history, style: text.headlineSmall),
                      ),
                      GhostButton(
                        label: l10n.newConversation,
                        icon: PhosphorIconsRegular.plus,
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          vm.startNewConversation(lang, userName);
                        },
                      ),
                    ],
                  ),
                  if (err != null) ...[
                    const SizedBox(height: Gap.md),
                    Container(
                      key: const Key('history_delete_error_banner'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: Gap.md,
                        vertical: Gap.xs + 2,
                      ),
                      decoration: BoxDecoration(
                        color: c.criticalSoft,
                        borderRadius: BorderRadius.circular(Radii.md),
                        border: Border.all(
                          color: c.critical.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            PhosphorIconsRegular.warningOctagon,
                            size: 16,
                            color: c.critical,
                          ),
                          const SizedBox(width: Gap.sm),
                          Expanded(
                            child: Text(
                              err,
                              style: text.bodySmall!.copyWith(
                                color: c.critical,
                              ),
                            ),
                          ),
                          IconButton(
                            icon: Icon(
                              PhosphorIconsRegular.x,
                              size: 16,
                              color: c.critical,
                            ),
                            visualDensity: VisualDensity.compact,
                            onPressed: vm.clearHistoryError,
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: Gap.lg),
                  if (history.isEmpty)
                    Flexible(
                      child: SingleChildScrollView(
                        child: EmptyState(
                          icon: PhosphorIconsRegular.chatCircleDots,
                          title: l10n.noHistoryTitle,
                          body: l10n.noHistoryBody,
                        ),
                      ),
                    )
                  else
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: history.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final conv = history[i];
                          final isActive = conv.id == vm.conversationId;
                          final isDeleting =
                              vm.deletingConversationId == conv.id;
                          return Dismissible(
                            key: ValueKey('dismiss_conversation_${conv.id}'),
                            direction: isDeleting
                                ? DismissDirection.none
                                : DismissDirection.endToStart,
                            background: Container(
                              alignment: Alignment.centerRight,
                              padding: const EdgeInsets.symmetric(
                                horizontal: Gap.lg,
                              ),
                              decoration: BoxDecoration(
                                color: c.criticalSoft,
                                borderRadius: BorderRadius.circular(Radii.sm),
                              ),
                              child: Icon(
                                Icons.delete_outline_rounded,
                                color: c.critical,
                                size: 20,
                              ),
                            ),
                            confirmDismiss: (_) => _deleteWithConfirmation(
                              ctx,
                              vm,
                              conv,
                              l10n,
                              lang,
                              userName,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Pressable(
                                      key: Key('open_conversation_${conv.id}'),
                                      onTap: isDeleting
                                          ? null
                                          : () {
                                              Navigator.of(ctx).pop();
                                              vm.openConversation(
                                                conv,
                                                lang: lang,
                                              );
                                            },
                                      borderRadius: BorderRadius.circular(
                                        Radii.sm,
                                      ),
                                      semanticLabel: conv.title,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: Gap.xs,
                                          vertical: Gap.sm + 2,
                                        ),
                                        decoration: isActive
                                            ? BoxDecoration(
                                                color: c.accentSoft.withValues(
                                                  alpha: 0.45,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(
                                                  Radii.sm,
                                                ),
                                              )
                                            : null,
                                        child: Row(
                                          children: [
                                            Icon(
                                              PhosphorIconsRegular
                                                  .chatCircleDots,
                                              size: 18,
                                              color: c.accent,
                                            ),
                                            const SizedBox(width: Gap.md),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Row(
                                                    children: [
                                                      Expanded(
                                                        child: Text(
                                                          conv.title,
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style:
                                                              text.titleSmall,
                                                        ),
                                                      ),
                                                      if (isActive) ...[
                                                        const SizedBox(
                                                          width: Gap.xs,
                                                        ),
                                                        Container(
                                                          padding:
                                                              const EdgeInsets
                                                                  .symmetric(
                                                            horizontal: 6,
                                                            vertical: 2,
                                                          ),
                                                          decoration:
                                                              BoxDecoration(
                                                            color: c.accentSoft,
                                                            borderRadius:
                                                                BorderRadius
                                                                    .circular(
                                                              Radii.pill,
                                                            ),
                                                          ),
                                                          child: Text(
                                                            l10n
                                                                .activeConversationBadge,
                                                            style: text
                                                                .labelSmall!
                                                                .copyWith(
                                                              color: c.accent,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    ],
                                                  ),
                                                  const SizedBox(height: 2),
                                                  Text(
                                                    '${l10n.messagesCount(conv.messages.length)} · ${l10n.relative(conv.startedAt)}',
                                                    style: text.bodySmall,
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: Gap.xs),
                                            Icon(
                                              PhosphorIconsRegular.caretRight,
                                              size: 16,
                                              color: c.inkFaint,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: Gap.xs),
                                  Tooltip(
                                    message: l10n.deleteConversation,
                                    child: Pressable(
                                      key: Key(
                                        'delete_conversation_${conv.id}',
                                      ),
                                      onTap: isDeleting
                                          ? null
                                          : () => _deleteWithConfirmation(
                                                ctx,
                                                vm,
                                                conv,
                                                l10n,
                                                lang,
                                                userName,
                                              ),
                                      borderRadius: BorderRadius.circular(
                                        Radii.sm,
                                      ),
                                      semanticLabel:
                                          '${l10n.deleteConversation}: ${conv.title}',
                                      child: Container(
                                        width: 40,
                                        height: 40,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: c.surfaceMuted,
                                          borderRadius: BorderRadius.circular(
                                            Radii.sm,
                                          ),
                                          border: Border.all(
                                            color: c.hairline,
                                          ),
                                        ),
                                        child: isDeleting
                                            ? SizedBox(
                                                width: 16,
                                                height: 16,
                                                child:
                                                    CircularProgressIndicator(
                                                  strokeWidth: 2,
                                                  color: c.critical,
                                                ),
                                              )
                                            : Icon(
                                                Icons.delete_outline_rounded,
                                                size: 18,
                                                color: c.critical,
                                              ),
                                      ),
                                    ),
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
    final user = context.watch<SessionViewModel>().user;
    final userName = user?.firstName ?? 'Yasmine';
    final accountKey = user == null
        ? 'default'
        : (user.uid.isNotEmpty ? user.uid : user.email);
    if (vm.activeAccountKey != accountKey) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          context
              .read<AssistantViewModel>()
              .ensureSeeded(lang, userName, accountKey: accountKey);
        }
      });
    }

    final currentCount = vm.messages.length;
    final lastMsg = vm.messages.isNotEmpty ? vm.messages.last : null;
    final currentTextLen = lastMsg?.text.length ?? 0;
    final currentActLabel = lastMsg?.activity?.currentLabel ?? '';
    if (currentCount != _lastMsgCount ||
        (vm.isThinking &&
            (currentTextLen != _lastMsgTextLen ||
                currentActLabel != _lastActivityLabel))) {
      _lastMsgCount = currentCount;
      _lastMsgTextLen = currentTextLen;
      _lastActivityLabel = currentActLabel;
      _scrollToBottom();
    }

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
                itemCount: vm.messages.length,
                itemBuilder: (context, index) {
                  final msg = vm.messages[index];
                  return _MessageBubble(
                    message: msg,
                    isPlaying: vm.playingMessageId == msg.id,
                    onToggleSpeak: () => vm.toggleSpeak(msg.id, lang),
                    onConfirmAction: () {
                      final ok = vm.confirmWateringAction(msg.id, lang: lang);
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
                    onCancelAction: () =>
                        vm.cancelWateringAction(msg.id, lang: lang),
                  );
                },
              ),
            ),

            // Model-generated follow-up suggestions strip / loading indicator
            if (vm.isLoadingSuggestions)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: Gap.page,
                  vertical: Gap.xs,
                ),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    key: const Key('suggestions_loading_indicator'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: Gap.md,
                      vertical: Gap.xs + 2,
                    ),
                    decoration: BoxDecoration(
                      color: c.surfaceMuted,
                      borderRadius: BorderRadius.circular(Radii.pill),
                      border: Border.all(color: c.hairline),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        LiveDot(color: c.accent, size: 6),
                        const SizedBox(width: Gap.xs + 2),
                        Icon(
                          PhosphorIconsRegular.sparkle,
                          size: 13,
                          color: c.accent,
                        ),
                        const SizedBox(width: Gap.xs + 2),
                        Text(
                          lang == 'fr'
                              ? 'Génération des suggestions...'
                              : 'Generating suggestions...',
                          style: text.labelSmall!.copyWith(
                            color: c.inkMuted,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else if (vm.suggestions.isNotEmpty)
              SingleChildScrollView(
                key: const Key('dynamic_suggestions_strip'),
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: Gap.page,
                  vertical: Gap.xs,
                ),
                child: Row(
                  children: [
                    for (final s in vm.suggestions) ...[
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
                        vm.liveTranscript.isNotEmpty
                            ? vm.liveTranscript
                            : l10n.listening,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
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

            // Voice error banner
            if (vm.voiceError != null && !vm.isListening)
              Container(
                margin: const EdgeInsets.fromLTRB(
                  Gap.page,
                  Gap.xs,
                  Gap.page,
                  0,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: Gap.md,
                  vertical: Gap.xs + 2,
                ),
                decoration: BoxDecoration(
                  color: c.criticalSoft,
                  borderRadius: BorderRadius.circular(Radii.md),
                  border: Border.all(color: c.critical.withValues(alpha: 0.3)),
                ),
                child: Row(
                  children: [
                    Icon(
                      PhosphorIconsRegular.warningOctagon,
                      size: 16,
                      color: c.critical,
                    ),
                    const SizedBox(width: Gap.sm),
                    Expanded(
                      child: Text(
                        vm.voiceError!,
                        style: text.bodySmall!.copyWith(color: c.critical),
                      ),
                    ),
                    IconButton(
                      icon: Icon(
                        PhosphorIconsRegular.x,
                        size: 16,
                        color: c.critical,
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: vm.clearVoiceError,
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
                      key: const Key('voice_mic_button'),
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
          value: '${gh.microclimate.airHumidity.round()}%',
          color: c.water,
        ),
        _ContextChip(
          icon: PhosphorIconsRegular.plant,
          value:
              '${gh.dryZonesCount} ${l10n.moistureDry} · ${gh.wetZonesCount} ${l10n.soilStatusLabel(SoilStatus.wet)}',
          color: gh.dryZonesCount > 0 ? c.warning : c.accent,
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
                    if (!isUser && message.activity != null) ...[
                      _AssistantActivityIndicator(activity: message.activity!),
                      if (message.text.isNotEmpty) const SizedBox(height: Gap.sm),
                    ],
                    if (message.text.isNotEmpty)
                      isUser
                          ? Text(
                              message.text,
                              style: text.bodyMedium!.copyWith(
                                color: c.onAccent,
                              ),
                            )
                          : MarkdownText(
                              data: message.text,
                              style: text.bodyMedium!.copyWith(color: c.ink),
                            ),
                    if (!isUser &&
                        !message.isStreaming &&
                        message.text.isNotEmpty) ...[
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

class _AssistantActivityIndicator extends StatefulWidget {
  const _AssistantActivityIndicator({required this.activity});

  final AssistantActivity activity;

  @override
  State<_AssistantActivityIndicator> createState() =>
      _AssistantActivityIndicatorState();
}

class _AssistantActivityIndicatorState
    extends State<_AssistantActivityIndicator> {
  bool _expanded = false;

  IconData _phaseIcon(AssistantPhase phase) {
    return switch (phase) {
      AssistantPhase.context => PhosphorIconsRegular.leaf,
      AssistantPhase.thinking => PhosphorIconsRegular.sparkle,
      AssistantPhase.toolCall => PhosphorIconsRegular.cpu,
      AssistantPhase.responding => PhosphorIconsRegular.waveform,
      AssistantPhase.done => PhosphorIconsRegular.checkCircle,
    };
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final act = widget.activity;
    final hasDetails =
        act.steps.isNotEmpty || act.thoughtBuffer.trim().isNotEmpty;

    final headerText = Text(
      act.currentLabel,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: text.labelMedium!.copyWith(
        color: act.isStreaming ? c.ink : c.inkMuted,
        fontWeight: FontWeight.w600,
      ),
    );

    return Container(
      decoration: BoxDecoration(
        color: c.surfaceMuted,
        borderRadius: BorderRadius.circular(Radii.md),
        border: Border.all(color: c.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Pressable(
            key: const Key('assistant_activity_toggle'),
            onTap: hasDetails
                ? () => setState(() => _expanded = !_expanded)
                : null,
            borderRadius: BorderRadius.circular(Radii.md),
            semanticLabel: act.currentLabel,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Gap.sm + 2,
                vertical: Gap.xs + 3,
              ),
              child: Row(
                children: [
                  if (act.isStreaming) ...[
                    LiveDot(color: c.accent, size: 6),
                    const SizedBox(width: Gap.xs + 2),
                  ],
                  Icon(
                    _phaseIcon(act.phase),
                    size: 14,
                    color: c.accent,
                  ),
                  const SizedBox(width: Gap.xs + 2),
                  Expanded(child: headerText),
                  if (hasDetails) ...[
                    const SizedBox(width: Gap.xs),
                    AnimatedRotation(
                      turns: _expanded ? 0.25 : 0.0,
                      duration: const Duration(milliseconds: 180),
                      child: Icon(
                        PhosphorIconsRegular.caretRight,
                        size: 14,
                        color: c.inkMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            child: _expanded && hasDetails
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Gap.sm + 2,
                      0,
                      Gap.sm + 2,
                      Gap.sm,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Divider(height: 1),
                        const SizedBox(height: Gap.xs + 2),
                        for (final step in act.steps)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(top: 3),
                                  child: step.completed
                                      ? Icon(
                                          PhosphorIconsRegular.checkCircle,
                                          size: 13,
                                          color: c.accent,
                                        )
                                      : LiveDot(color: c.accent, size: 6),
                                ),
                                const SizedBox(width: Gap.xs + 2),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        step.label,
                                        style: text.bodySmall!.copyWith(
                                          color: c.ink,
                                          fontWeight: step.completed
                                              ? FontWeight.w400
                                              : FontWeight.w600,
                                        ),
                                      ),
                                      if (step.detail != null &&
                                          step.detail!.isNotEmpty)
                                        Text(
                                          step.detail!,
                                          style: AppTheme.mono(
                                            size: 11,
                                            color: c.inkMuted,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (act.thoughtBuffer.trim().isNotEmpty) ...[
                          const SizedBox(height: Gap.xs),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(Gap.sm),
                            decoration: BoxDecoration(
                              color: c.surface,
                              borderRadius: BorderRadius.circular(Radii.sm),
                              border: Border.all(color: c.hairline),
                            ),
                            child: Text(
                              act.thoughtBuffer.trim(),
                              style: text.bodySmall!.copyWith(
                                color: c.inkMuted,
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}
