import React, { useEffect, useMemo, useRef, useState } from "react";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import {
  Bot,
  CheckCircle2,
  ChevronRight,
  Cpu,
  History,
  PenLine,
  Plus,
  Send,
  Sparkles,
  Sprout,
  Square,
  Trash2,
  X,
} from "lucide-react";
import {
  deleteConversationApi,
  fetchAssistantSuggestionsApi,
  fetchConversationsApi,
  getApiErrorMessage,
  streamAssistantChatApi,
} from "@/services/api";
import type {
  AssistantActivity,
  AssistantActivityStep,
  AssistantPhase,
  SavedConversation,
} from "@/types/greencare";
import { useAuth } from "@/context/AuthContext";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { cn, formatUnixTime } from "@/lib/utils";

const ACTIVE_CONV_STORAGE_PREFIX = "gc_active_conversation_id";

function activeConvStorageKey(uid?: string): string | null {
  return uid ? `${ACTIVE_CONV_STORAGE_PREFIX}:${uid}` : null;
}

function readStoredConvId(uid?: string): string | undefined {
  const key = activeConvStorageKey(uid);
  if (!key) return undefined;
  try {
    return localStorage.getItem(key) || undefined;
  } catch {
    return undefined;
  }
}

interface ConsoleMessage {
  id: string;
  sender: "USER" | "ASSISTANT";
  text: string;
  isStreaming?: boolean;
  activity?: AssistantActivity;
  toolInfo?: string;
}

interface AgronomistChatConsoleProps {
  selectedZone: string;
  zoneLabel?: string;
}

function renderFormattedInline(line: string): React.ReactNode {
  const parts = line.split(/(\*\*[^*]+\*\*|`[^`]+`)/g);
  return parts.map((part, idx) => {
    if (part.startsWith("**") && part.endsWith("**") && part.length > 4) {
      return (
        <strong key={idx} className="font-semibold text-ink">
          {part.slice(2, -2)}
        </strong>
      );
    }
    if (part.startsWith("`") && part.endsWith("`") && part.length > 2) {
      return (
        <code
          key={idx}
          className="rounded bg-surfaceMuted px-1 py-0.5 font-mono text-[11px] text-ink"
        >
          {part.slice(1, -1)}
        </code>
      );
    }
    return <React.Fragment key={idx}>{part}</React.Fragment>;
  });
}

const FormattedReply: React.FC<{ text: string }> = ({ text }) => {
  const lines = text.split("\n");
  return (
    <div className="space-y-1 text-xs leading-relaxed text-ink">
      {lines.map((line, i) => {
        const trimmed = line.trim();
        if (!trimmed) return <div key={i} className="h-1" />;
        if (/^#{1,3}\s+/.test(trimmed)) {
          return (
            <div key={i} className="font-semibold text-ink pt-0.5">
              {renderFormattedInline(trimmed.replace(/^#{1,3}\s+/, ""))}
            </div>
          );
        }
        if (/^[-*•]\s+/.test(trimmed)) {
          return (
            <div key={i} className="flex items-start gap-1.5 pl-1">
              <span className="mt-1.5 h-1 w-1 shrink-0 rounded-full bg-accent" />
              <span>{renderFormattedInline(trimmed.replace(/^[-*•]\s+/, ""))}</span>
            </div>
          );
        }
        return <div key={i}>{renderFormattedInline(line)}</div>;
      })}
    </div>
  );
};

const PhaseIcon: React.FC<{ phase: AssistantPhase }> = ({ phase }) => {
  switch (phase) {
    case "context":
      return <Sprout className="h-3.5 w-3.5 text-accent" />;
    case "thinking":
      return <Sparkles className="h-3.5 w-3.5 text-accent" />;
    case "tool_call":
      return <Cpu className="h-3.5 w-3.5 text-accent" />;
    case "responding":
      return <PenLine className="h-3.5 w-3.5 text-accent" />;
    case "done":
      return <CheckCircle2 className="h-3.5 w-3.5 text-accent" />;
  }
};

const ActivityIndicator: React.FC<{ activity: AssistantActivity }> = ({ activity }) => {
  const [expanded, setExpanded] = useState(false);
  const hasDetails = activity.steps.length > 0 || activity.thoughtBuffer.trim().length > 0;

  return (
    <div className="mb-2 rounded-lg border border-hairline bg-surfaceMuted/80">
      <button
        type="button"
        onClick={() => hasDetails && setExpanded((v) => !v)}
        disabled={!hasDetails}
        className="flex w-full items-center gap-2 px-2.5 py-1.5 text-left"
      >
        {activity.isStreaming && (
          <span className="h-2 w-2 shrink-0 rounded-full bg-accent animate-pulse" />
        )}
        <span className="shrink-0">
          <PhaseIcon phase={activity.phase} />
        </span>
        <span
          className={cn(
            "flex-1 truncate text-[11px] font-semibold",
            activity.isStreaming ? "gc-shimmer-text" : "text-inkMuted"
          )}
        >
          {activity.currentLabel}
        </span>
        {hasDetails && (
          <ChevronRight
            className={cn(
              "h-3.5 w-3.5 shrink-0 text-inkMuted transition-transform duration-150",
              expanded && "rotate-90"
            )}
          />
        )}
      </button>

      {expanded && hasDetails && (
        <div className="space-y-1.5 border-t border-hairline px-2.5 py-2 text-[11px]">
          {activity.steps.map((step, idx) => (
            <div key={idx} className="flex items-start gap-2">
              {step.completed ? (
                <CheckCircle2 className="mt-0.5 h-3 w-3 shrink-0 text-accent" />
              ) : (
                <span className="mt-1.5 h-1.5 w-1.5 shrink-0 rounded-full bg-accent animate-pulse" />
              )}
              <div className="min-w-0 flex-1">
                <div className={cn(step.completed ? "text-inkMuted" : "font-medium text-ink")}>
                  {step.label}
                </div>
                {step.detail && (
                  <div className="truncate font-mono text-[10px] text-inkFaint">{step.detail}</div>
                )}
              </div>
            </div>
          ))}

          {activity.thoughtBuffer.trim() && (
            <div className="mt-1.5 max-h-28 overflow-y-auto rounded border border-hairline bg-surface p-2 text-[11px] italic text-inkMuted whitespace-pre-wrap">
              {activity.thoughtBuffer.trim()}
            </div>
          )}
        </div>
      )}
    </div>
  );
};

function conversationTitle(conv: SavedConversation): string {
  const firstUser = conv.messages?.find((m) => m.sender === "USER");
  if (!firstUser?.text) return conv.id;
  return firstUser.text.length > 52 ? `${firstUser.text.slice(0, 49)}...` : firstUser.text;
}

export const AgronomistChatConsole: React.FC<AgronomistChatConsoleProps> = ({
  selectedZone,
  zoneLabel,
}) => {
  const queryClient = useQueryClient();
  const { user } = useAuth();
  const userUid = user?.uid;
  const convQueryKey = ["assistant-conversations", userUid ?? "anon"] as const;

  const [chatInput, setChatInput] = useState("");
  const [chatLoading, setChatLoading] = useState(false);
  const [conversationId, setConversationId] = useState<string | undefined>(() =>
    readStoredConvId(userUid)
  );
  const [chatHistory, setChatHistory] = useState<ConsoleMessage[]>([]);
  const [suggestions, setSuggestions] = useState<string[]>([]);
  const [suggestionsLoading, setSuggestionsLoading] = useState(false);
  const [historyOpen, setHistoryOpen] = useState(false);
  const [deletingConvId, setDeletingConvId] = useState<string | null>(null);

  const scrollContainerRef = useRef<HTMLDivElement | null>(null);
  const abortControllerRef = useRef<AbortController | null>(null);
  const restoredInitialRef = useRef(false);
  const prevUidRef = useRef<string | undefined>(userUid);
  const msgSeqRef = useRef(0);
  const nextMsgId = () => `msg_${Date.now()}_${++msgSeqRef.current}`;

  const { data: savedConversations = [], isFetching: historyFetching } = useQuery({
    queryKey: convQueryKey,
    queryFn: fetchConversationsApi,
    enabled: Boolean(userUid),
    staleTime: 30_000,
  });

  // Reset console state immediately whenever the authenticated user changes
  useEffect(() => {
    if (prevUidRef.current === userUid) return;
    prevUidRef.current = userUid;
    abortControllerRef.current?.abort();
    setChatLoading(false);
    setChatHistory([]);
    setSuggestions([]);
    setSuggestionsLoading(false);
    setHistoryOpen(false);
    restoredInitialRef.current = false;
    setConversationId(readStoredConvId(userUid));
  }, [userUid]);

  // Persist active conversationId per user across page reloads
  useEffect(() => {
    const key = activeConvStorageKey(userUid);
    if (!key) return;
    try {
      if (conversationId) {
        localStorage.setItem(key, conversationId);
      } else {
        localStorage.removeItem(key);
      }
    } catch {
      // ignore storage errors
    }
  }, [conversationId, userUid]);

  const loadStarterSuggestions = async (prevSuggestions: string[] = []) => {
    setSuggestionsLoading(true);
    try {
      const res = await fetchAssistantSuggestionsApi({
        language: "en",
        messages: [],
        previous_suggestions: prevSuggestions,
      });
      setSuggestions(Array.isArray(res.suggestions) ? res.suggestions : []);
    } catch {
      setSuggestions([]);
    } finally {
      setSuggestionsLoading(false);
    }
  };

  // Restore saved conversation on mount if active conversationId exists in backend DB;
  // otherwise load model-generated starter recommendations.
  useEffect(() => {
    if (!userUid || restoredInitialRef.current || historyFetching) return;
    if (conversationId) {
      const found = savedConversations.find((c) => c.id === conversationId);
      if (found) {
        restoredInitialRef.current = true;
        loadSavedConversation(found);
        return;
      }
    }
    if (!restoredInitialRef.current && chatHistory.length === 0) {
      restoredInitialRef.current = true;
      if (conversationId) {
        setConversationId(undefined);
      }
      void loadStarterSuggestions();
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [userUid, savedConversations, historyFetching]);

  useEffect(() => {
    return () => {
      abortControllerRef.current?.abort();
    };
  }, []);

  useEffect(() => {
    const el = scrollContainerRef.current;
    if (el) {
      el.scrollTop = el.scrollHeight;
    }
  }, [chatHistory, suggestionsLoading]);

  const loadSavedConversation = (conv: SavedConversation) => {
    abortControllerRef.current?.abort();
    setChatLoading(false);
    setConversationId(conv.id);
    setChatHistory(
      (conv.messages || []).map((m, idx) => ({
        id: `${conv.id}_${idx}`,
        sender: m.sender === "USER" ? "USER" : "ASSISTANT",
        text: m.text,
        toolInfo:
          m.action_suggested && typeof m.action_suggested === "object"
            ? `Action: ${String((m.action_suggested as Record<string, unknown>).zone_id ?? selectedZone)}`
            : undefined,
      }))
    );
    const savedSugg = Array.isArray(conv.suggestions) ? conv.suggestions : [];
    setSuggestions(savedSugg);
    setHistoryOpen(false);
    if (savedSugg.length === 0) {
      setSuggestionsLoading(true);
      fetchAssistantSuggestionsApi({
        conversation_id: conv.id,
        language: "en",
      })
        .then((res) => setSuggestions(Array.isArray(res.suggestions) ? res.suggestions : []))
        .catch(() => {})
        .finally(() => setSuggestionsLoading(false));
    }
  };

  const handleNewConversation = () => {
    abortControllerRef.current?.abort();
    setChatLoading(false);
    const prev = suggestions;
    setConversationId(undefined);
    setChatHistory([]);
    setSuggestions([]);
    setHistoryOpen(false);
    void loadStarterSuggestions(prev);
  };

  const handleDeleteConversation = async (e: React.MouseEvent, convId: string) => {
    e.stopPropagation();
    setDeletingConvId(convId);
    try {
      await deleteConversationApi(convId);
      if (conversationId === convId) {
        handleNewConversation();
      }
      await queryClient.invalidateQueries({ queryKey: convQueryKey });
    } finally {
      setDeletingConvId(null);
    }
  };

  const handleStopStreaming = () => {
    abortControllerRef.current?.abort();
  };

  const handleSendChat = async (promptText?: string) => {
    const text = (promptText ?? chatInput).trim();
    if (!text || chatLoading) return;

    const prevSuggestions = suggestions;
    setChatInput("");
    setSuggestions([]);
    setSuggestionsLoading(false);
    setHistoryOpen(false);

    const userMsgId = nextMsgId();
    const assistantMsgId = nextMsgId();
    const initialLabel = "Reading greenhouse telemetry...";

    setChatHistory((prev) => [
      ...prev,
      { id: userMsgId, sender: "USER", text },
      {
        id: assistantMsgId,
        sender: "ASSISTANT",
        text: "",
        isStreaming: true,
        activity: {
          phase: "context",
          currentLabel: initialLabel,
          thoughtBuffer: "",
          steps: [{ phase: "context", label: initialLabel, completed: false }],
          isStreaming: true,
        },
      },
    ]);
    setChatLoading(true);

    const controller = new AbortController();
    abortControllerRef.current = controller;

    const updateAssistant = (updater: (msg: ConsoleMessage) => ConsoleMessage) => {
      setChatHistory((prev) =>
        prev.map((m) => (m.id === assistantMsgId ? updater(m) : m))
      );
    };

    try {
      await streamAssistantChatApi(
        {
          message: text,
          zone_id: selectedZone,
          conversation_id: conversationId,
          previous_suggestions: prevSuggestions,
        },
        (evt) => {
          switch (evt.type) {
            case "status": {
              const nextPhase = evt.phase;
              const nextLabel = evt.label || "Working...";
              updateAssistant((m) => {
                const act = m.activity ?? {
                  phase: nextPhase,
                  currentLabel: nextLabel,
                  thoughtBuffer: "",
                  steps: [],
                  isStreaming: true,
                };
                const steps: AssistantActivityStep[] = act.steps.map((s) =>
                  s.phase !== nextPhase && !s.completed ? { ...s, completed: true } : s
                );
                const exists = steps.some(
                  (s) => s.phase === nextPhase && s.label === nextLabel && !s.completed
                );
                if (!exists && nextLabel) {
                  steps.push({
                    phase: nextPhase,
                    label: nextLabel,
                    detail: evt.detail,
                    completed: false,
                  });
                }
                return {
                  ...m,
                  activity: {
                    ...act,
                    phase: nextPhase,
                    currentLabel: nextLabel,
                    steps,
                    isStreaming: true,
                  },
                };
              });
              break;
            }
            case "thought": {
              updateAssistant((m) => {
                const act = m.activity ?? {
                  phase: "thinking",
                  currentLabel: "Thinking...",
                  thoughtBuffer: "",
                  steps: [],
                  isStreaming: true,
                };
                const nextPhase = act.phase === "responding" ? "responding" : "thinking";
                const nextLabel =
                  act.phase === "context" ? "Thinking..." : act.currentLabel;
                return {
                  ...m,
                  activity: {
                    ...act,
                    phase: nextPhase,
                    currentLabel: nextLabel,
                    thoughtBuffer: act.thoughtBuffer + evt.delta,
                  },
                };
              });
              break;
            }
            case "tool": {
              const toolLabel = `Tool: ${evt.name}`;
              updateAssistant((m) => {
                const act = m.activity ?? {
                  phase: "tool_call",
                  currentLabel: `Calling ${evt.name}...`,
                  thoughtBuffer: "",
                  steps: [],
                  isStreaming: true,
                };
                const steps = [...act.steps];
                if (evt.status === "calling") {
                  steps.push({
                    phase: "tool_call",
                    label: toolLabel,
                    detail: evt.detail,
                    completed: false,
                  });
                  return {
                    ...m,
                    activity: {
                      ...act,
                      phase: "tool_call",
                      currentLabel: `Calling ${evt.name}...`,
                      steps,
                    },
                  };
                }
                let idx = -1;
                for (let i = steps.length - 1; i >= 0; i -= 1) {
                  if (steps[i].phase === "tool_call" && !steps[i].completed) {
                    idx = i;
                    break;
                  }
                }
                if (idx !== -1) {
                  steps[idx] = {
                    ...steps[idx],
                    completed: true,
                    detail: evt.detail ?? steps[idx].detail,
                  };
                } else {
                  steps.push({
                    phase: "tool_call",
                    label: toolLabel,
                    detail: evt.detail,
                    completed: true,
                  });
                }
                return {
                  ...m,
                  activity: {
                    ...act,
                    phase: "tool_call",
                    currentLabel: `Completed ${evt.name}`,
                    steps,
                  },
                };
              });
              if (evt.status === "done") {
                void queryClient.invalidateQueries({ queryKey: ["live-telemetry"] });
              }
              break;
            }
            case "token": {
              updateAssistant((m) => {
                const act = m.activity ?? {
                  phase: "responding",
                  currentLabel: "Writing response...",
                  thoughtBuffer: "",
                  steps: [],
                  isStreaming: true,
                };
                const steps = act.steps.map((s) =>
                  s.phase !== "responding" && !s.completed ? { ...s, completed: true } : s
                );
                if (!steps.some((s) => s.phase === "responding")) {
                  steps.push({
                    phase: "responding",
                    label: "Writing response...",
                    completed: false,
                  });
                }
                return {
                  ...m,
                  text: m.text + evt.delta,
                  activity: {
                    ...act,
                    phase: "responding",
                    currentLabel: "Writing response...",
                    steps,
                  },
                };
              });
              break;
            }
            case "suggestions_loading": {
              setSuggestionsLoading(true);
              break;
            }
            case "done": {
              if (evt.conversation_id) {
                setConversationId(evt.conversation_id);
              }
              const executedTools = (evt.tool_calls || [])
                .filter((t) => Boolean(t.executed))
                .map((t) => `${String(t.tool || "actuator")}(${String(t.zone_id || selectedZone)})`)
                .join(", ");

              updateAssistant((m) => {
                const act = m.activity;
                const doneSteps = (act?.steps ?? []).map((s) =>
                  s.completed ? s : { ...s, completed: true }
                );
                const toolCount = doneSteps.filter((s) => s.phase === "tool_call").length;
                const doneLabel =
                  toolCount > 0
                    ? `Done · ${toolCount} ${toolCount === 1 ? "tool" : "tools"}`
                    : "Finished thinking";
                return {
                  ...m,
                  text: m.text || evt.reply || "",
                  isStreaming: false,
                  toolInfo: executedTools ? `Executed: ${executedTools}` : undefined,
                  activity: act
                    ? {
                        ...act,
                        phase: "done",
                        currentLabel: doneLabel,
                        steps: doneSteps,
                        isStreaming: false,
                      }
                    : undefined,
                };
              });
              setSuggestions(Array.isArray(evt.suggestions) ? evt.suggestions : []);
              setSuggestionsLoading(false);
              void queryClient.invalidateQueries({ queryKey: ["live-telemetry"] });
              void queryClient.invalidateQueries({ queryKey: convQueryKey });
              break;
            }
          }
        },
        controller.signal
      );
    } catch (err) {
      const isAbort = err instanceof DOMException && err.name === "AbortError";
      updateAssistant((m) => {
        const act = m.activity;
        const doneSteps = (act?.steps ?? []).map((s) => ({ ...s, completed: true }));
        return {
          ...m,
          text:
            m.text ||
            (isAbort ? "Generation stopped." : `Error: ${getApiErrorMessage(err)}`),
          isStreaming: false,
          activity: act
            ? {
                ...act,
                phase: "done",
                currentLabel: isAbort ? "Stopped" : "Interrupted",
                steps: doneSteps,
                isStreaming: false,
              }
            : undefined,
        };
      });
      setSuggestionsLoading(false);
    } finally {
      setChatLoading(false);
      abortControllerRef.current = null;
    }
  };

  const activeConvBadge = useMemo(() => {
    if (!conversationId) return null;
    return savedConversations.find((c) => c.id === conversationId);
  }, [conversationId, savedConversations]);

  return (
    <Card className="flex flex-col lg:col-span-5">
      <CardHeader className="pb-3">
        <div className="flex items-center justify-between gap-2">
          <div className="flex items-center gap-2">
            <Bot className="h-5 w-5 text-accent" />
            <CardTitle>AI Agronomist Console</CardTitle>
          </div>
          <div className="flex items-center gap-1.5">
            <Badge variant="default">Streaming</Badge>
            <Button
              type="button"
              variant={historyOpen ? "default" : "outline"}
              size="sm"
              onClick={() => setHistoryOpen((v) => !v)}
              title="Saved conversations"
              aria-label="Toggle conversation history"
              className="h-7 gap-1 px-2 text-xs"
            >
              <History className="h-3.5 w-3.5" />
              <span>{savedConversations.length}</span>
            </Button>
            <Button
              type="button"
              variant="outline"
              size="sm"
              onClick={handleNewConversation}
              title="New conversation"
              aria-label="Start new conversation"
              className="h-7 px-2 text-xs"
            >
              <Plus className="h-3.5 w-3.5" />
            </Button>
          </div>
        </div>
        <CardDescription>
          Ask about {zoneLabel || selectedZone} or instruct the agent to manage actuators.
          {activeConvBadge && (
            <span className="ml-1 font-mono text-[10px] text-accent">
              · Saved chat active
            </span>
          )}
        </CardDescription>
      </CardHeader>

      <CardContent className="flex flex-1 flex-col justify-between space-y-3">
        {historyOpen ? (
          <div className="flex h-72 flex-col rounded-xl border border-hairline bg-canvas p-3">
            <div className="mb-2 flex items-center justify-between border-b border-hairline pb-2">
              <span className="text-xs font-semibold text-ink">
                Saved Conversations ({savedConversations.length})
              </span>
              <button
                type="button"
                onClick={() => setHistoryOpen(false)}
                className="rounded p-1 text-inkMuted hover:bg-surfaceMuted hover:text-ink"
                aria-label="Close history"
              >
                <X className="h-3.5 w-3.5" />
              </button>
            </div>
            <div className="flex-1 space-y-2 overflow-y-auto pr-1">
              {savedConversations.length === 0 ? (
                <div className="flex h-full items-center justify-center text-center text-xs text-inkMuted">
                  No preserved chats yet. Start chatting to save history in the backend.
                </div>
              ) : (
                savedConversations.map((conv) => {
                  const isActive = conv.id === conversationId;
                  return (
                    <div
                      key={conv.id}
                      onClick={() => loadSavedConversation(conv)}
                      role="button"
                      tabIndex={0}
                      onKeyDown={(e) => {
                        if (e.key === "Enter" || e.key === " ") loadSavedConversation(conv);
                      }}
                      className={cn(
                        "flex cursor-pointer items-center justify-between gap-2 rounded-lg border px-3 py-2 transition-colors",
                        isActive
                          ? "border-accent bg-accentSoft/60"
                          : "border-hairline bg-surface hover:bg-surfaceMuted"
                      )}
                    >
                      <div className="min-w-0 flex-1">
                        <div className="truncate text-xs font-medium text-ink">
                          {conversationTitle(conv)}
                        </div>
                        <div className="mt-0.5 font-mono text-[10px] text-inkMuted">
                          {(conv.messages || []).length} msgs · {formatUnixTime(conv.timestamp)}
                        </div>
                      </div>
                      <button
                        type="button"
                        disabled={deletingConvId === conv.id}
                        onClick={(e) => void handleDeleteConversation(e, conv.id)}
                        className="rounded p-1 text-inkMuted hover:bg-criticalSoft hover:text-critical"
                        aria-label={`Delete conversation ${conv.id}`}
                      >
                        <Trash2 className="h-3.5 w-3.5" />
                      </button>
                    </div>
                  );
                })
              )}
            </div>
          </div>
        ) : (
          <>
            {/* Model-generated suggestions strip / shimmer loading */}
            {suggestionsLoading ? (
              <div className="flex flex-wrap items-center gap-1.5">
                <div className="inline-flex items-center gap-1.5 rounded-full border border-hairline bg-canvas px-2.5 py-1 text-[11px] font-medium">
                  <span className="h-1.5 w-1.5 rounded-full bg-accent animate-pulse" />
                  <Sparkles className="h-3 w-3 text-accent" />
                  <span className="gc-shimmer-text">Generating suggestions...</span>
                </div>
                <div className="gc-shimmer-bar h-6 w-28 rounded-full" />
                <div className="gc-shimmer-bar h-6 w-24 rounded-full" />
              </div>
            ) : suggestions.length > 0 ? (
              <div className="flex flex-wrap gap-1.5">
                {suggestions.map((chip) => (
                  <button
                    key={chip}
                    type="button"
                    disabled={chatLoading}
                    onClick={() => void handleSendChat(chip)}
                    className="inline-flex items-center gap-1 rounded-full border border-hairline bg-canvas px-2.5 py-1 text-xs text-inkMuted transition-colors hover:border-accent hover:text-accent disabled:opacity-50"
                  >
                    <Sparkles className="h-3 w-3 text-accent" />
                    <span>{chip}</span>
                  </button>
                ))}
              </div>
            ) : null}

            {/* Streaming Messages Viewport */}
            <div
              ref={scrollContainerRef}
              className="h-64 space-y-2.5 overflow-y-auto rounded-xl border border-hairline bg-canvas p-3"
            >
              {chatHistory.length === 0 ? (
                <div className="flex h-full items-center justify-center text-center text-xs text-inkMuted">
                  Messages stream in real time with live telemetry across all zones and are
                  automatically preserved in the backend.
                </div>
              ) : (
                chatHistory.map((msg) => (
                  <div
                    key={msg.id}
                    className={cn(
                      "max-w-[92%] rounded-xl px-3 py-2 text-xs leading-relaxed",
                      msg.sender === "USER"
                        ? "ml-auto whitespace-pre-line bg-accent text-onAccent"
                        : "mr-auto border border-hairline bg-surface text-ink"
                    )}
                  >
                    {msg.sender === "ASSISTANT" && msg.activity && (
                      <ActivityIndicator activity={msg.activity} />
                    )}

                    {msg.sender === "USER" ? (
                      <div>{msg.text}</div>
                    ) : msg.text ? (
                      <FormattedReply text={msg.text} />
                    ) : msg.isStreaming ? (
                      <div className="space-y-1.5 py-1">
                        <div className="gc-shimmer-bar h-2.5 w-48 rounded" />
                        <div className="gc-shimmer-bar h-2.5 w-36 rounded" />
                      </div>
                    ) : null}

                    {msg.toolInfo && (
                      <div className="mt-1.5 inline-block rounded bg-accentSoft px-2 py-0.5 font-mono text-[10px] font-semibold text-accent">
                        {msg.toolInfo}
                      </div>
                    )}
                  </div>
                ))
              )}
            </div>
          </>
        )}

        {/* Composer */}
        <form
          onSubmit={(e) => {
            e.preventDefault();
            void handleSendChat();
          }}
          className="flex gap-2"
        >
          <Input
            placeholder={`Ask Agronomist about ${selectedZone}...`}
            value={chatInput}
            onChange={(e) => setChatInput(e.target.value)}
            disabled={chatLoading}
          />
          {chatLoading ? (
            <Button
              type="button"
              variant="outline"
              onClick={handleStopStreaming}
              aria-label="Stop response"
              title="Stop streaming"
            >
              <Square className="h-4 w-4 text-critical" />
            </Button>
          ) : (
            <Button type="submit" disabled={!chatInput.trim()} aria-label="Send message">
              <Send className="h-4 w-4" />
            </Button>
          )}
        </form>
      </CardContent>
    </Card>
  );
};
