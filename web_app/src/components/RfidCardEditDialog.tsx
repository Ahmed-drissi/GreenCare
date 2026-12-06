import React, { useEffect, useState } from "react";
import { ref, update } from "firebase/database";
import { Check, ShieldAlert, ShieldCheck } from "lucide-react";
import { rtdb } from "@/firebase/config";
import type { AccessZone, RfidCard } from "@/types/greencare";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Dialog } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { cn } from "@/lib/utils";

interface RfidCardEditDialogProps {
  open: boolean;
  card: RfidCard | null;
  zones: AccessZone[];
  defaultStatus?: "AUTHORIZED" | "BLOCKED";
  initialZoneId?: string;
  onClose: () => void;
  onSaved?: () => void;
}

export const RfidCardEditDialog: React.FC<RfidCardEditDialogProps> = ({
  open,
  card,
  zones,
  defaultStatus,
  initialZoneId,
  onClose,
  onSaved,
}) => {
  const [name, setName] = useState("");
  const [status, setStatus] = useState<"AUTHORIZED" | "BLOCKED">("AUTHORIZED");
  const [selectedZones, setSelectedZones] = useState<Record<string, boolean>>({});
  const [error, setError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    if (!open || !card) return;
    setName(card.name || "");
    const resolvedStatus =
      defaultStatus ?? (card.status === "BLOCKED" ? "BLOCKED" : "AUTHORIZED");
    setStatus(resolvedStatus);

    const initialMap: Record<string, boolean> = {};
    if (card.allowed_zones) {
      for (const [zId, allowed] of Object.entries(card.allowed_zones)) {
        if (allowed) initialMap[zId] = true;
      }
    }
    if (initialZoneId && zones.some((z) => z.id === initialZoneId)) {
      initialMap[initialZoneId] = true;
    }
    setSelectedZones(initialMap);
    setError(null);
  }, [open, card, defaultStatus, initialZoneId, zones]);

  const toggleZone = (zoneId: string) => {
    setSelectedZones((prev) => {
      const next = { ...prev };
      if (next[zoneId]) {
        delete next[zoneId];
      } else {
        next[zoneId] = true;
      }
      return next;
    });
  };

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!card || !rtdb) return;

    const trimmedName = name.trim();
    if (status === "AUTHORIZED" && !trimmedName) {
      setError("Assigned person or label is required when authorizing a tag.");
      return;
    }

    setSaving(true);
    setError(null);
    try {
      const now = Date.now();
      const allowedZonesPayload =
        Object.keys(selectedZones).length > 0 ? selectedZones : null;

      await update(ref(rtdb, `greencare/rfid_cards/${card.uid}`), {
        uid: card.uid,
        name: trimmedName,
        status,
        allowed_zones: allowedZonesPayload,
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
      title="Manage RFID Tag"
      description={card ? `Configure access permissions for UID ${card.uid}` : undefined}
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
              Assigned Person / Label {status === "AUTHORIZED" && <span className="text-critical">*</span>}
            </label>
            <Input
              value={name}
              onChange={(e) => setName(e.target.value)}
              placeholder="e.g., Amine Benali (Head Grower)"
              autoFocus
            />
          </div>

          <div>
            <label className="mb-1.5 block text-xs font-medium text-inkMuted">Access Status</label>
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
                Authorized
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

          <div>
            <div className="mb-1.5 flex items-center justify-between">
              <label className="text-xs font-medium text-inkMuted">Allowed Zones</label>
              <span className="text-[11px] text-inkMuted">
                {Object.keys(selectedZones).length} selected
              </span>
            </div>
            {zones.length === 0 ? (
              <div className="rounded-lg border border-dashed border-hairline p-3 text-xs text-inkMuted">
                No zones configured yet. Create zones in the Zones tab to assign zone permissions.
              </div>
            ) : (
              <div className="max-h-48 space-y-1.5 overflow-y-auto rounded-lg border border-hairline bg-canvas p-2">
                {zones.map((zone) => {
                  const checked = Boolean(selectedZones[zone.id]);
                  return (
                    <label
                      key={zone.id}
                      className={cn(
                        "flex cursor-pointer items-center justify-between rounded-md border px-3 py-2 text-sm transition-colors",
                        checked
                          ? "border-accent/50 bg-accentSoft/40 text-ink"
                          : "border-transparent bg-surface hover:bg-surfaceMuted"
                      )}
                    >
                      <div className="flex items-center gap-2.5">
                        <input
                          type="checkbox"
                          checked={checked}
                          onChange={() => toggleZone(zone.id)}
                          className="sr-only"
                        />
                        <span
                          className={cn(
                            "flex h-4 w-4 items-center justify-center rounded border transition-colors",
                            checked
                              ? "border-accent bg-accent text-onAccent"
                              : "border-hairline bg-surface"
                          )}
                        >
                          {checked && <Check className="h-3 w-3" />}
                        </span>
                        <span className="font-medium">{zone.name}</span>
                      </div>
                      {!zone.is_active && (
                        <Badge variant="secondary" className="text-[10px]">
                          Inactive
                        </Badge>
                      )}
                    </label>
                  );
                })}
              </div>
            )}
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
              {saving ? "Saving..." : "Save Tag Permissions"}
            </Button>
          </div>
        </form>
      )}
    </Dialog>
  );
};
