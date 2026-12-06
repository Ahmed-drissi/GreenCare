import React, { useEffect, useRef, useState } from "react";
import { onValue, ref, update } from "firebase/database";
import { AlertTriangle, ShieldAlert, ShieldCheck, UserCheck, X } from "lucide-react";
import { isFirebaseConfigured, rtdb } from "@/firebase/config";
import type { RfidCard, RfidLastScan } from "@/types/greencare";
import { RfidCardEditDialog } from "@/components/RfidCardEditDialog";
import { Button } from "@/components/ui/button";
import { formatMsTime } from "@/lib/utils";

export const RfidScanAlertBanner: React.FC = () => {
  const pageLoadTsRef = useRef<number>(Date.now());
  const [lastScan, setLastScan] = useState<RfidLastScan | null>(null);
  const [dismissedTs, setDismissedTs] = useState<number | null>(null);
  const [cardsMap, setCardsMap] = useState<Record<string, RfidCard>>({});
  const [editingCard, setEditingCard] = useState<RfidCard | null>(null);
  const [busyAction, setBusyAction] = useState<"grant" | "block" | null>(null);

  useEffect(() => {
    if (!isFirebaseConfigured || !rtdb) return;

    const unsubScan = onValue(ref(rtdb, "greencare/rfid_last_scan"), (snap) => {
      const val = snap.val() as RfidLastScan | null;
      if (val && val.uid) {
        setLastScan(val);
      }
    });

    const unsubCards = onValue(ref(rtdb, "greencare/rfid_cards"), (snap) => {
      const val = snap.val() as Record<string, RfidCard> | null;
      setCardsMap(val || {});
    });

    return () => {
      unsubScan();
      unsubCards();
    };
  }, []);

  const isActiveAlert =
    Boolean(lastScan) &&
    lastScan!.status === "UNRECOGNIZED" &&
    lastScan!.timestamp > pageLoadTsRef.current &&
    lastScan!.timestamp !== dismissedTs;

  const handleOpenAuthorize = () => {
    if (!lastScan) return;
    const existing = cardsMap[lastScan.uid];
    setEditingCard(
      existing
        ? { ...existing, uid: existing.uid || lastScan.uid }
        : {
            uid: lastScan.uid,
            name: lastScan.name && lastScan.name !== "Unknown" ? lastScan.name : "",
            status: "UNRECOGNIZED",
            first_seen: lastScan.timestamp,
            last_seen: lastScan.timestamp,
          }
    );
  };

  const handleQuickAuthorize = async () => {
    if (!lastScan || !rtdb) return;
    setBusyAction("grant");
    try {
      const existing = cardsMap[lastScan.uid];
      await update(ref(rtdb, `greencare/rfid_cards/${lastScan.uid}`), {
        uid: lastScan.uid,
        name:
          existing?.name ||
          (lastScan.name && lastScan.name !== "Unknown" ? lastScan.name : ""),
        status: "AUTHORIZED",
        allowed_zones: null,
        first_seen: existing?.first_seen || lastScan.timestamp,
        last_seen: existing?.last_seen || lastScan.timestamp,
      });
      setDismissedTs(lastScan.timestamp);
    } finally {
      setBusyAction(null);
    }
  };

  const handleQuickBlock = async () => {
    if (!lastScan || !rtdb) return;
    setBusyAction("block");
    try {
      const existing = cardsMap[lastScan.uid];
      await update(ref(rtdb, `greencare/rfid_cards/${lastScan.uid}`), {
        uid: lastScan.uid,
        name:
          existing?.name ??
          (lastScan.name && lastScan.name !== "Unknown" ? lastScan.name : ""),
        status: "BLOCKED",
        allowed_zones: null,
        first_seen: existing?.first_seen || lastScan.timestamp,
        last_seen: existing?.last_seen || lastScan.timestamp,
      });
      setDismissedTs(lastScan.timestamp);
    } finally {
      setBusyAction(null);
    }
  };

  return (
    <>
      {isActiveAlert && lastScan && (
        <div
          role="alert"
          className="mb-6 flex flex-col gap-3 rounded-xl border border-warning/40 bg-warningSoft px-4 py-3.5 shadow-sm sm:flex-row sm:items-center sm:justify-between"
        >
          <div className="flex items-start gap-3">
            <div className="mt-0.5 flex h-9 w-9 shrink-0 items-center justify-center rounded-lg bg-warning/20 text-warning">
              <AlertTriangle className="h-5 w-5" />
            </div>
            <div>
              <div className="flex flex-wrap items-center gap-2">
                <span className="text-sm font-semibold text-ink">
                  Unrecognized RFID Tag Scanned
                </span>
                <code className="rounded bg-surface px-2 py-0.5 font-mono text-xs font-bold text-ink">
                  {lastScan.uid}
                </code>
              </div>
              <p className="mt-0.5 text-xs text-inkMuted">
                Farm Access Gate · Scanned at {formatMsTime(lastScan.timestamp)}
              </p>
            </div>
          </div>

          <div className="flex flex-wrap items-center gap-2">
            <Button
              size="sm"
              onClick={handleQuickAuthorize}
              disabled={busyAction !== null}
              className="gap-1.5"
            >
              <ShieldCheck className="h-3.5 w-3.5" />
              {busyAction === "grant" ? "Granting..." : "Grant Farm Access"}
            </Button>
            <Button
              size="sm"
              variant="outline"
              onClick={handleOpenAuthorize}
              disabled={busyAction !== null}
              className="gap-1.5"
            >
              <UserCheck className="h-3.5 w-3.5" />
              Assign Name
            </Button>
            <Button
              size="sm"
              variant="destructive"
              onClick={handleQuickBlock}
              disabled={busyAction !== null}
              className="gap-1.5"
            >
              <ShieldAlert className="h-3.5 w-3.5" />
              {busyAction === "block" ? "Blocking..." : "Block Tag"}
            </Button>
            <button
              type="button"
              onClick={() => setDismissedTs(lastScan.timestamp)}
              className="rounded-md p-1.5 text-inkMuted hover:bg-surface/60 hover:text-ink"
              aria-label="Dismiss alert"
            >
              <X className="h-4 w-4" />
            </button>
          </div>
        </div>
      )}

      <RfidCardEditDialog
        open={Boolean(editingCard)}
        card={editingCard}
        defaultStatus="AUTHORIZED"
        onClose={() => setEditingCard(null)}
        onSaved={() => {
          if (lastScan) setDismissedTs(lastScan.timestamp);
        }}
      />
    </>
  );
};
