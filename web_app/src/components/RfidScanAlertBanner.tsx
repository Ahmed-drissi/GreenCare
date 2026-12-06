import React, { useEffect, useMemo, useRef, useState } from "react";
import { onValue, ref, update } from "firebase/database";
import { AlertTriangle, ShieldAlert, UserCheck, X } from "lucide-react";
import { isFirebaseConfigured, rtdb } from "@/firebase/config";
import type { AccessZone, RfidCard, RfidLastScan } from "@/types/greencare";
import { RfidCardEditDialog } from "@/components/RfidCardEditDialog";
import { Button } from "@/components/ui/button";
import { formatMsTime } from "@/lib/utils";

export const RfidScanAlertBanner: React.FC = () => {
  const pageLoadTsRef = useRef<number>(Date.now());
  const [lastScan, setLastScan] = useState<RfidLastScan | null>(null);
  const [dismissedTs, setDismissedTs] = useState<number | null>(null);
  const [zonesMap, setZonesMap] = useState<Record<string, AccessZone>>({});
  const [cardsMap, setCardsMap] = useState<Record<string, RfidCard>>({});
  const [editingCard, setEditingCard] = useState<RfidCard | null>(null);
  const [blocking, setBlocking] = useState(false);

  useEffect(() => {
    if (!isFirebaseConfigured || !rtdb) return;

    const unsubScan = onValue(ref(rtdb, "greencare/rfid_last_scan"), (snap) => {
      const val = snap.val() as RfidLastScan | null;
      if (val && val.uid) {
        setLastScan(val);
      }
    });

    const unsubZones = onValue(ref(rtdb, "greencare/zones"), (snap) => {
      const val = snap.val() as Record<string, AccessZone> | null;
      setZonesMap(val || {});
    });

    const unsubCards = onValue(ref(rtdb, "greencare/rfid_cards"), (snap) => {
      const val = snap.val() as Record<string, RfidCard> | null;
      setCardsMap(val || {});
    });

    return () => {
      unsubScan();
      unsubZones();
      unsubCards();
    };
  }, []);

  const zonesList = useMemo(
    () =>
      Object.entries(zonesMap).map(([id, z]) => ({
        ...z,
        id: z.id || z.live?.zone_id || id,
        name: z.name || z.live?.zone_name || id,
        is_active: z.is_active ?? true,
        created_at: z.created_at || z.live?.last_updated || 0,
        updated_at: z.updated_at || z.live?.last_updated || 0,
      })),
    [zonesMap]
  );

  const isActiveAlert =
    Boolean(lastScan) &&
    lastScan!.status === "UNRECOGNIZED" &&
    lastScan!.timestamp > pageLoadTsRef.current &&
    lastScan!.timestamp !== dismissedTs;

  const zoneName = useMemo(() => {
    if (!lastScan?.zone_id) return "Unspecified Zone";
    const z = zonesMap[lastScan.zone_id];
    return z?.name || z?.live?.zone_name || lastScan.zone_id;
  }, [lastScan, zonesMap]);

  const handleOpenAuthorize = () => {
    if (!lastScan) return;
    const existing = cardsMap[lastScan.uid];
    setEditingCard(
      existing
        ? { ...existing, uid: existing.uid || lastScan.uid }
        : {
            uid: lastScan.uid,
            name: lastScan.name || "",
            status: "UNRECOGNIZED",
            allowed_zones: {},
            first_seen: lastScan.timestamp,
            last_seen: lastScan.timestamp,
          }
    );
  };

  const handleQuickBlock = async () => {
    if (!lastScan || !rtdb) return;
    setBlocking(true);
    try {
      const existing = cardsMap[lastScan.uid];
      await update(ref(rtdb, `greencare/rfid_cards/${lastScan.uid}`), {
        uid: lastScan.uid,
        name: existing?.name ?? lastScan.name ?? "",
        status: "BLOCKED",
        allowed_zones: existing?.allowed_zones ?? null,
        first_seen: existing?.first_seen || lastScan.timestamp,
        last_seen: existing?.last_seen || lastScan.timestamp,
      });
      setDismissedTs(lastScan.timestamp);
    } finally {
      setBlocking(false);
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
                Zone: <span className="font-medium text-ink">{zoneName}</span> · Scanned at{" "}
                {formatMsTime(lastScan.timestamp)}
              </p>
            </div>
          </div>

          <div className="flex flex-wrap items-center gap-2">
            <Button size="sm" onClick={handleOpenAuthorize} className="gap-1.5">
              <UserCheck className="h-3.5 w-3.5" />
              Authorize &amp; Assign Name
            </Button>
            <Button
              size="sm"
              variant="destructive"
              onClick={handleQuickBlock}
              disabled={blocking}
              className="gap-1.5"
            >
              <ShieldAlert className="h-3.5 w-3.5" />
              {blocking ? "Blocking..." : "Block Tag"}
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
        zones={zonesList}
        defaultStatus="AUTHORIZED"
        initialZoneId={lastScan?.zone_id}
        onClose={() => setEditingCard(null)}
        onSaved={() => {
          if (lastScan) setDismissedTs(lastScan.timestamp);
        }}
      />
    </>
  );
};
