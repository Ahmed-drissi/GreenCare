import React, { useEffect, useRef, useState } from "react";
import { ref, update } from "firebase/database";
import { ShieldAlert, ShieldCheck } from "lucide-react";
import { rtdb } from "@/firebase/config";
import type { RfidCard } from "@/types/greencare";
import { Button } from "@/components/ui/button";
import { Dialog } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { cn } from "@/lib/utils";

interface RfidCardEditDialogProps {
  open: boolean;
  card: RfidCard | null;
  defaultStatus?: "AUTHORIZED" | "BLOCKED";
  onClose: () => void;
  onSaved?: () => void;
}

export const RfidCardEditDialog: React.FC<RfidCardEditDialogProps> = ({
  open,
  card,
  defaultStatus,
  onClose,
  onSaved,
}) => {
  const [name, setName] = useState("");
  const [status, setStatus] = useState<"AUTHORIZED" | "BLOCKED">("AUTHORIZED");
  const [error, setError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const initKeyRef = useRef<string | null>(null);

  useEffect(() => {
    if (!open || !card) {
      initKeyRef.current = null;
      return;
    }
    const nextKey = `${card.uid}:${defaultStatus ?? ""}`;
    if (initKeyRef.current === nextKey) return;
    initKeyRef.current = nextKey;

    setName(card.name || "");
    const resolvedStatus =
      defaultStatus ?? (card.status === "BLOCKED" ? "BLOCKED" : "AUTHORIZED");
    setStatus(resolvedStatus);
    setError(null);
  }, [open, card, defaultStatus]);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!card || !rtdb) return;

    const trimmedName = name.trim();
    setSaving(true);
    setError(null);
    try {
      const now = Date.now();
      await update(ref(rtdb, `greencare/rfid_cards/${card.uid}`), {
        uid: card.uid,
        name: trimmedName,
        status,
        allowed_zones: null,
        first_seen: card.first_seen || now,
        last_seen: card.last_seen || now,
      });
      onSaved?.();
      onClose();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Failed to save RFID card.");
    } finally {
      setSaving(false);
    }
  };

  return (
    <Dialog
      open={open && Boolean(card)}
      onClose={onClose}
      title="Manage Farm RFID Tag"
      description={
        card
          ? `Configure farm-wide access for UID ${card.uid}`
          : undefined
      }
      className="max-w-lg"
    >
      {card && (
        <form onSubmit={handleSubmit} className="space-y-4">
          <div className="flex items-center justify-between rounded-lg border border-hairline bg-canvas px-3 py-2">
            <span className="text-xs font-medium text-inkMuted">Tag UID</span>
            <code className="rounded bg-surfaceMuted px-2 py-0.5 font-mono text-xs font-semibold text-ink">
              {card.uid}
            </code>
          </div>

          <div>
            <label className="mb-1 block text-xs font-medium text-inkMuted">
              Assigned Person / Label
            </label>
            <Input
              value={name}
              onChange={(e) => setName(e.target.value)}
              placeholder="e.g., Amine Benali (Head Grower)"
              autoFocus
            />
          </div>

          <div>
            <label className="mb-1.5 block text-xs font-medium text-inkMuted">
              Farm Access Status
            </label>
            <div className="grid grid-cols-2 gap-2">
              <button
                type="button"
                onClick={() => setStatus("AUTHORIZED")}
                className={cn(
                  "flex items-center justify-center gap-2 rounded-lg border px-3 py-2 text-sm font-medium transition-colors",
                  status === "AUTHORIZED"
                    ? "border-accent bg-accentSoft text-accent"
                    : "border-hairline bg-surface text-inkMuted hover:bg-surfaceMuted"
                )}
              >
                <ShieldCheck className="h-4 w-4" />
                Authorized (Full Farm)
              </button>
              <button
                type="button"
                onClick={() => setStatus("BLOCKED")}
                className={cn(
                  "flex items-center justify-center gap-2 rounded-lg border px-3 py-2 text-sm font-medium transition-colors",
                  status === "BLOCKED"
                    ? "border-critical bg-criticalSoft text-critical"
                    : "border-hairline bg-surface text-inkMuted hover:bg-surfaceMuted"
                )}
              >
                <ShieldAlert className="h-4 w-4" />
                Blocked
              </button>
            </div>
          </div>

          {error && (
            <div className="rounded-lg bg-criticalSoft px-3 py-2 text-xs text-critical">
              {error}
            </div>
          )}

          <div className="flex justify-end gap-2 pt-2">
            <Button type="button" variant="outline" onClick={onClose} disabled={saving}>
              Cancel
            </Button>
            <Button type="submit" disabled={saving}>
              {saving ? "Saving..." : "Save Access"}
            </Button>
          </div>
        </form>
      )}
    </Dialog>
  );
};
