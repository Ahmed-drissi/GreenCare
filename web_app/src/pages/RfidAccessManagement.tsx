import React, { useEffect, useMemo, useState } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { onValue, ref, remove, set, update } from "firebase/database";
import {
  CreditCard,
  Edit3,
  MapPin,
  Plus,
  ShieldAlert,
  Trash2,
} from "lucide-react";
import { isFirebaseConfigured, rtdb } from "@/firebase/config";
import { deleteZoneFromBackendApi, syncZoneToBackendApi } from "@/services/api";
import type { AccessZone, RfidCard, RfidCardStatus } from "@/types/greencare";
import { RfidCardEditDialog } from "@/components/RfidCardEditDialog";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Dialog } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Select } from "@/components/ui/select";
import { Switch } from "@/components/ui/switch";
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from "@/components/ui/table";
import { cn, formatMsTime } from "@/lib/utils";

type ActiveTab = "cards" | "zones";
type StatusFilter = "ALL" | RfidCardStatus;

const STATUS_BADGE_VARIANT: Record<RfidCardStatus, "default" | "warning" | "critical"> = {
  AUTHORIZED: "default",
  UNRECOGNIZED: "warning",
  BLOCKED: "critical",
};

export const RfidAccessManagement: React.FC = () => {
  const queryClient = useQueryClient();
  const [activeTab, setActiveTab] = useState<ActiveTab>("cards");
  const [cardsMap, setCardsMap] = useState<Record<string, RfidCard>>({});
  const [zonesMap, setZonesMap] = useState<Record<string, AccessZone>>({});
  const [loading, setLoading] = useState(true);
  const [actionError, setActionError] = useState<string | null>(null);

  // Cards filters & dialogs
  const [statusFilter, setStatusFilter] = useState<StatusFilter>("ALL");
  const [zoneFilter, setZoneFilter] = useState<string>("ALL");
  const [editingCard, setEditingCard] = useState<RfidCard | null>(null);
  const [deletingCard, setDeletingCard] = useState<RfidCard | null>(null);
  const [cardMutationBusy, setCardMutationBusy] = useState(false);

  // Zones dialogs & form state
  const [zoneDialogOpen, setZoneDialogOpen] = useState(false);
  const [editingZone, setEditingZone] = useState<AccessZone | null>(null);
  const [zoneName, setZoneName] = useState("");
  const [zoneDescription, setZoneDescription] = useState("");
  const [zoneIsActive, setZoneIsActive] = useState(true);
  const [zoneFormError, setZoneFormError] = useState<string | null>(null);
  const [zoneSaving, setZoneSaving] = useState(false);
  const [deletingZone, setDeletingZone] = useState<AccessZone | null>(null);
  const [zoneDeletingBusy, setZoneDeletingBusy] = useState(false);

  useEffect(() => {
    if (!isFirebaseConfigured || !rtdb) {
      setLoading(false);
      return;
    }

    let cardsLoaded = false;
    let zonesLoaded = false;
    const markLoaded = () => {
      if (cardsLoaded && zonesLoaded) setLoading(false);
    };

    const unsubCards = onValue(
      ref(rtdb, "greencare/rfid_cards"),
      (snap) => {
        setCardsMap((snap.val() as Record<string, RfidCard> | null) || {});
        cardsLoaded = true;
        markLoaded();
      },
      (err) => {
        setActionError(err.message);
        setLoading(false);
      }
    );

    const unsubZones = onValue(
      ref(rtdb, "greencare/zones"),
      (snap) => {
        setZonesMap((snap.val() as Record<string, AccessZone> | null) || {});
        zonesLoaded = true;
        markLoaded();
      },
      (err) => {
        setActionError(err.message);
        setLoading(false);
      }
    );

    return () => {
      unsubCards();
      unsubZones();
    };
  }, []);

  const zones = useMemo<AccessZone[]>(() => {
    return Object.entries(zonesMap)
      .map(([id, z]) => ({
        ...z,
        id: z.id || z.live?.zone_id || id,
        name: z.name || z.live?.zone_name || id,
        is_active: z.is_active ?? true,
        created_at: z.created_at || z.live?.last_updated || 0,
        updated_at: z.updated_at || z.live?.last_updated || 0,
      }))
      .sort((a, b) => a.id.localeCompare(b.id));
  }, [zonesMap]);

  const cards = useMemo<RfidCard[]>(() => {
    return Object.entries(cardsMap)
      .map(([uid, card]) => ({
        ...card,
        uid: card.uid || uid,
      }))
      .sort((a, b) => (b.last_seen || 0) - (a.last_seen || 0));
  }, [cardsMap]);

  const statusCounts = useMemo(() => {
    const counts = { ALL: cards.length, UNRECOGNIZED: 0, AUTHORIZED: 0, BLOCKED: 0 };
    for (const c of cards) {
      if (c.status in counts) {
        counts[c.status] += 1;
      }
    }
    return counts;
  }, [cards]);

  const filteredCards = useMemo(() => {
    return cards.filter((card) => {
      if (statusFilter !== "ALL" && card.status !== statusFilter) return false;
      if (zoneFilter === "NONE") {
        const hasAny =
          card.allowed_zones && Object.values(card.allowed_zones).some(Boolean);
        return !hasAny;
      }
      if (zoneFilter !== "ALL") {
        return Boolean(card.allowed_zones?.[zoneFilter]);
      }
      return true;
    });
  }, [cards, statusFilter, zoneFilter]);

  const authorizedCountByZone = useMemo(() => {
    const counts: Record<string, number> = {};
    for (const card of cards) {
      if (card.status !== "AUTHORIZED" || !card.allowed_zones) continue;
      for (const [zId, allowed] of Object.entries(card.allowed_zones)) {
        if (allowed) {
          counts[zId] = (counts[zId] || 0) + 1;
        }
      }
    }
    return counts;
  }, [cards]);

  const cardsReferencingDeletingZone = useMemo(() => {
    if (!deletingZone) return [];
    return cards.filter((c) => Boolean(c.allowed_zones?.[deletingZone.id]));
  }, [cards, deletingZone]);

  // Card actions
  const handleBlockCard = async (card: RfidCard) => {
    if (!rtdb) return;
    setActionError(null);
    setCardMutationBusy(true);
    try {
      await update(ref(rtdb, `greencare/rfid_cards/${card.uid}`), {
        status: "BLOCKED",
      });
    } catch (err) {
      setActionError(err instanceof Error ? err.message : "Failed to block tag.");
    } finally {
      setCardMutationBusy(false);
    }
  };

  const handleConfirmDeleteCard = async () => {
    if (!rtdb || !deletingCard) return;
    setActionError(null);
    setCardMutationBusy(true);
    try {
      await remove(ref(rtdb, `greencare/rfid_cards/${deletingCard.uid}`));
      setDeletingCard(null);
    } catch (err) {
      setActionError(err instanceof Error ? err.message : "Failed to delete tag.");
    } finally {
      setCardMutationBusy(false);
    }
  };

  // Zone actions
  const openCreateZone = () => {
    setEditingZone(null);
    setZoneName("");
    setZoneDescription("");
    setZoneIsActive(true);
    setZoneFormError(null);
    setZoneDialogOpen(true);
  };

  const openEditZone = (zone: AccessZone) => {
    setEditingZone(zone);
    setZoneName(zone.name);
    setZoneDescription(zone.description || "");
    setZoneIsActive(zone.is_active ?? true);
    setZoneFormError(null);
    setZoneDialogOpen(true);
  };

  const handleSaveZone = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!rtdb) return;
    const trimmedName = zoneName.trim();
    if (!trimmedName) {
      setZoneFormError("Zone name is required.");
      return;
    }

    setZoneSaving(true);
    setZoneFormError(null);
    setActionError(null);
    try {
      const now = Date.now();
      const trimmedDesc = zoneDescription.trim();

      if (editingZone) {
        await update(ref(rtdb, `greencare/zones/${editingZone.id}`), {
          name: trimmedName,
          description: trimmedDesc || null,
          is_active: zoneIsActive,
          updated_at: now,
          "live/zone_id": editingZone.id,
          "live/zone_name": trimmedName,
        });
        await syncZoneToBackendApi(editingZone.id, {
          name: trimmedName,
          description: trimmedDesc,
        });
      } else {
        const maxZoneNum = zones.reduce((max, z) => {
          const match = /^zone_(\d+)$/.exec(z.id);
          return match ? Math.max(max, Number(match[1])) : max;
        }, 0);
        const zoneId = `zone_${maxZoneNum + 1}`;
        await set(ref(rtdb, `greencare/zones/${zoneId}`), {
          ...(trimmedDesc ? { description: trimmedDesc } : {}),
          ...(zoneIsActive === false ? { is_active: false } : {}),
          live: {
            zone_id: zoneId,
            zone_name: trimmedName,
            sensors: {
              temperature_c: 24.0,
              humidity_percent: 62,
              soil_status: "Wet",
              rain_status: "No Rain",
              gas_status: "Clean Air",
              light_status: "Bright",
            },
            actuators: {
              pump: "OFF",
              fan: "OFF",
              light: "OFF",
              rain_shelter: "Closed",
            },
            last_updated: now,
          },
        });
        await syncZoneToBackendApi(zoneId, {
          name: trimmedName,
          description: trimmedDesc,
        });
      }
      await queryClient.invalidateQueries({ queryKey: ["live-telemetry"] });
      setZoneDialogOpen(false);
    } catch (err) {
      setZoneFormError(err instanceof Error ? err.message : "Failed to save zone.");
    } finally {
      setZoneSaving(false);
    }
  };

  const handleToggleZoneActive = async (zone: AccessZone, nextActive: boolean) => {
    if (!rtdb) return;
    setActionError(null);
    try {
      await update(ref(rtdb, `greencare/zones/${zone.id}`), {
        is_active: nextActive,
        updated_at: Date.now(),
      });
    } catch (err) {
      setActionError(err instanceof Error ? err.message : "Failed to update zone status.");
    }
  };

  const handleConfirmDeleteZone = async () => {
    if (!rtdb || !deletingZone) return;
    setZoneDeletingBusy(true);
    setActionError(null);
    try {
      const updates: Record<string, null> = {
        [`greencare/zones/${deletingZone.id}`]: null,
      };
      for (const card of cardsReferencingDeletingZone) {
        updates[`greencare/rfid_cards/${card.uid}/allowed_zones/${deletingZone.id}`] = null;
      }
      await update(ref(rtdb), updates);
      await deleteZoneFromBackendApi(deletingZone.id);
      await queryClient.invalidateQueries({ queryKey: ["live-telemetry"] });
      setDeletingZone(null);
    } catch (err) {
      setActionError(err instanceof Error ? err.message : "Failed to delete zone.");
    } finally {
      setZoneDeletingBusy(false);
    }
  };

  if (!isFirebaseConfigured || !rtdb) {
    return (
      <div className="space-y-6">
        <div>
          <h1 className="text-2xl font-bold tracking-tight">RFID Access &amp; Zone Management</h1>
          <p className="text-sm text-inkMuted">
            Real-time RFID tag authorization and facility zone access control.
          </p>
        </div>
        <Card>
          <CardHeader>
            <CardTitle>Firebase Realtime Database Not Configured</CardTitle>
            <CardDescription>
              Configure `VITE_FIREBASE_API_KEY`, `VITE_FIREBASE_PROJECT_ID`, and
              `VITE_FIREBASE_DATABASE_URL` in your environment to enable live RFID &amp; Zone
              management.
            </CardDescription>
          </CardHeader>
        </Card>
      </div>
    );
  }

  return (
    <div className="space-y-6">
      {/* Header */}
      <div className="flex flex-col gap-4 sm:flex-row sm:items-center sm:justify-between">
        <div>
          <h1 className="text-2xl font-bold tracking-tight">RFID Access &amp; Zone Management</h1>
          <p className="text-sm text-inkMuted">
            Authorize RFID tags, monitor unrecognized scans, and manage facility access zones in
            real time.
          </p>
        </div>
        {activeTab === "zones" && (
          <Button onClick={openCreateZone} className="gap-1.5 self-start sm:self-auto">
            <Plus className="h-4 w-4" />
            Add Zone
          </Button>
        )}
      </div>

      {/* Top-level Module Tabs */}
      <div className="flex items-center gap-2 border-b border-hairline">
        <button
          type="button"
          onClick={() => setActiveTab("cards")}
          className={cn(
            "inline-flex items-center gap-2 border-b-2 px-4 py-2.5 text-sm font-medium transition-colors",
            activeTab === "cards"
              ? "border-accent text-accent"
              : "border-transparent text-inkMuted hover:text-ink"
          )}
        >
          <CreditCard className="h-4 w-4" />
          RFID Cards
          <Badge variant="secondary" className="ml-0.5 text-[11px]">
            {cards.length}
          </Badge>
          {statusCounts.UNRECOGNIZED > 0 && (
            <Badge variant="warning" className="text-[11px]">
              {statusCounts.UNRECOGNIZED} new
            </Badge>
          )}
        </button>

        <button
          type="button"
          onClick={() => setActiveTab("zones")}
          className={cn(
            "inline-flex items-center gap-2 border-b-2 px-4 py-2.5 text-sm font-medium transition-colors",
            activeTab === "zones"
              ? "border-accent text-accent"
              : "border-transparent text-inkMuted hover:text-ink"
          )}
        >
          <MapPin className="h-4 w-4" />
          Zones
          <Badge variant="secondary" className="ml-0.5 text-[11px]">
            {zones.length}
          </Badge>
        </button>
      </div>

      {actionError && (
        <div className="rounded-lg border border-critical/30 bg-criticalSoft px-4 py-2.5 text-sm text-critical">
          {actionError}
        </div>
      )}

      {loading ? (
        <div className="rounded-xl border border-hairline bg-surface p-8 text-center text-sm text-inkMuted">
          Connecting to Firebase Realtime Database...
        </div>
      ) : activeTab === "cards" ? (
        <Card>
          <CardHeader className="flex flex-col gap-4 sm:flex-row sm:items-center sm:justify-between">
            <div>
              <CardTitle>RFID Cards Registry</CardTitle>
              <CardDescription>
                Sorted by most recently scanned. Changes sync immediately to RTDB.
              </CardDescription>
            </div>

            <div className="flex flex-wrap items-center gap-2">
              <div className="flex flex-wrap items-center gap-1 rounded-lg border border-hairline bg-canvas p-1">
                {(
                  [
                    { key: "ALL", label: "All", count: statusCounts.ALL },
                    { key: "UNRECOGNIZED", label: "Unrecognized", count: statusCounts.UNRECOGNIZED },
                    { key: "AUTHORIZED", label: "Authorized", count: statusCounts.AUTHORIZED },
                    { key: "BLOCKED", label: "Blocked", count: statusCounts.BLOCKED },
                  ] as const
                ).map((tab) => (
                  <button
                    key={tab.key}
                    type="button"
                    onClick={() => setStatusFilter(tab.key)}
                    className={cn(
                      "rounded-md px-2.5 py-1 text-xs font-medium transition-colors",
                      statusFilter === tab.key
                        ? "bg-surface text-ink shadow-sm"
                        : "text-inkMuted hover:text-ink"
                    )}
                  >
                    {tab.label} ({tab.count})
                  </button>
                ))}
              </div>

              <Select
                value={zoneFilter}
                onChange={(e) => setZoneFilter(e.target.value)}
                className="w-44"
                aria-label="Filter by zone"
              >
                <option value="ALL">All Zones</option>
                {zones.map((z) => (
                  <option key={z.id} value={z.id}>
                    {z.name}
                  </option>
                ))}
                <option value="NONE">No Zones Assigned</option>
              </Select>
            </div>
          </CardHeader>

          <CardContent className="p-0">
            <Table>
              <TableHeader>
                <TableRow>
                  <TableHead>UID</TableHead>
                  <TableHead>Assigned Person / Label</TableHead>
                  <TableHead>Status</TableHead>
                  <TableHead>Allowed Zones</TableHead>
                  <TableHead>Last Seen</TableHead>
                  <TableHead className="text-right">Actions</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {filteredCards.length === 0 ? (
                  <TableRow>
                    <TableCell colSpan={6} className="py-8 text-center text-sm text-inkMuted">
                      {cards.length === 0
                        ? "No RFID cards recorded yet. Scan a tag at any zone reader to begin."
                        : "No RFID cards match the selected filters."}
                    </TableCell>
                  </TableRow>
                ) : (
                  filteredCards.map((card) => {
                    const allowedZoneIds = card.allowed_zones
                      ? Object.entries(card.allowed_zones)
                          .filter(([, allowed]) => Boolean(allowed))
                          .map(([zId]) => zId)
                      : [];

                    return (
                      <TableRow key={card.uid}>
                        <TableCell>
                          <code className="rounded bg-surfaceMuted px-2 py-0.5 font-mono text-xs font-semibold text-ink">
                            {card.uid}
                          </code>
                        </TableCell>
                        <TableCell>
                          {card.name ? (
                            <span className="font-medium text-ink">{card.name}</span>
                          ) : (
                            <span className="italic text-inkMuted">Unassigned</span>
                          )}
                        </TableCell>
                        <TableCell>
                          <Badge variant={STATUS_BADGE_VARIANT[card.status] || "secondary"}>
                            {card.status}
                          </Badge>
                        </TableCell>
                        <TableCell>
                          {allowedZoneIds.length === 0 ? (
                            <span className="text-xs text-inkMuted">None</span>
                          ) : (
                            <div className="flex flex-wrap gap-1">
                              {allowedZoneIds.map((zId) => (
                                <Badge key={zId} variant="secondary" className="text-[11px]">
                                  {zonesMap[zId]?.name || zonesMap[zId]?.live?.zone_name || zId}
                                </Badge>
                              ))}
                            </div>
                          )}
                        </TableCell>
                        <TableCell className="text-xs text-inkMuted">
                          {formatMsTime(card.last_seen)}
                        </TableCell>
                        <TableCell className="text-right">
                          <div className="inline-flex items-center gap-1.5">
                            <Button
                              size="sm"
                              variant="outline"
                              onClick={() => setEditingCard(card)}
                              className="h-8 gap-1 px-2.5 text-xs"
                            >
                              <Edit3 className="h-3.5 w-3.5" />
                              Edit / Assign
                            </Button>
                            {card.status !== "BLOCKED" && (
                              <Button
                                size="sm"
                                variant="destructive"
                                onClick={() => handleBlockCard(card)}
                                disabled={cardMutationBusy}
                                className="h-8 gap-1 px-2.5 text-xs"
                              >
                                <ShieldAlert className="h-3.5 w-3.5" />
                                Block
                              </Button>
                            )}
                            <Button
                              size="sm"
                              variant="ghost"
                              onClick={() => setDeletingCard(card)}
                              disabled={cardMutationBusy}
                              className="h-8 px-2 text-critical hover:bg-criticalSoft hover:text-critical"
                              aria-label={`Delete tag ${card.uid}`}
                            >
                              <Trash2 className="h-3.5 w-3.5" />
                            </Button>
                          </div>
                        </TableCell>
                      </TableRow>
                    );
                  })
                )}
              </TableBody>
            </Table>
          </CardContent>
        </Card>
      ) : (
        <Card>
          <CardHeader className="flex flex-row items-center justify-between">
            <div>
              <CardTitle>Facility Access Zones</CardTitle>
              <CardDescription>
                Manage greenhouse and storage zones used for RFID access permissions.
              </CardDescription>
            </div>
            <Button size="sm" onClick={openCreateZone} className="gap-1.5">
              <Plus className="h-4 w-4" />
              Add Zone
            </Button>
          </CardHeader>
          <CardContent className="p-0">
            <Table>
              <TableHeader>
                <TableRow>
                  <TableHead>Zone Name</TableHead>
                  <TableHead>Description</TableHead>
                  <TableHead>Status</TableHead>
                  <TableHead>Authorized Cards</TableHead>
                  <TableHead className="text-right">Actions</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {zones.length === 0 ? (
                  <TableRow>
                    <TableCell colSpan={5} className="py-8 text-center text-sm text-inkMuted">
                      No zones created yet. Click &ldquo;Add Zone&rdquo; to create your first zone.
                    </TableCell>
                  </TableRow>
                ) : (
                  zones.map((zone) => {
                    const authCount = authorizedCountByZone[zone.id] || 0;
                    return (
                      <TableRow key={zone.id}>
                        <TableCell className="font-medium text-ink">{zone.name}</TableCell>
                        <TableCell className="max-w-xs truncate text-xs text-inkMuted">
                          {zone.description || "--"}
                        </TableCell>
                        <TableCell>
                          <div className="flex items-center gap-2.5">
                            <Switch
                              checked={zone.is_active}
                              onCheckedChange={(checked) => handleToggleZoneActive(zone, checked)}
                              aria-label={`Toggle ${zone.name} active state`}
                            />
                            <Badge variant={zone.is_active ? "default" : "secondary"}>
                              {zone.is_active ? "Active" : "Inactive"}
                            </Badge>
                          </div>
                        </TableCell>
                        <TableCell>
                          <Badge variant="water">{authCount} authorized</Badge>
                        </TableCell>
                        <TableCell className="text-right">
                          <div className="inline-flex items-center gap-1.5">
                            <Button
                              size="sm"
                              variant="outline"
                              onClick={() => openEditZone(zone)}
                              className="h-8 gap-1 px-2.5 text-xs"
                            >
                              <Edit3 className="h-3.5 w-3.5" />
                              Edit
                            </Button>
                            <Button
                              size="sm"
                              variant="ghost"
                              onClick={() => setDeletingZone(zone)}
                              className="h-8 px-2 text-critical hover:bg-criticalSoft hover:text-critical"
                              aria-label={`Delete zone ${zone.name}`}
                            >
                              <Trash2 className="h-3.5 w-3.5" />
                            </Button>
                          </div>
                        </TableCell>
                      </TableRow>
                    );
                  })
                )}
              </TableBody>
            </Table>
          </CardContent>
        </Card>
      )}

      {/* Edit / Authorize / Block RFID Card Dialog */}
      <RfidCardEditDialog
        open={Boolean(editingCard)}
        card={editingCard}
        zones={zones}
        onClose={() => setEditingCard(null)}
      />

      {/* Delete RFID Card Confirmation Dialog */}
      <Dialog
        open={Boolean(deletingCard)}
        onClose={() => setDeletingCard(null)}
        title="Delete RFID Tag"
        description={
          deletingCard
            ? `Permanently remove tag ${deletingCard.uid} from the registry?`
            : undefined
        }
      >
        {deletingCard && (
          <div className="space-y-4">
            <p className="text-sm text-inkMuted">
              This will delete{" "}
              <span className="font-semibold text-ink">
                {deletingCard.name || deletingCard.uid}
              </span>{" "}
              from <code className="font-mono text-xs">/greencare/rfid_cards</code>. If scanned
              again later, it will reappear as <Badge variant="warning">UNRECOGNIZED</Badge>.
            </p>
            <div className="flex justify-end gap-2">
              <Button
                variant="outline"
                onClick={() => setDeletingCard(null)}
                disabled={cardMutationBusy}
              >
                Cancel
              </Button>
              <Button
                variant="destructive"
                onClick={handleConfirmDeleteCard}
                disabled={cardMutationBusy}
              >
                {cardMutationBusy ? "Deleting..." : "Delete Tag"}
              </Button>
            </div>
          </div>
        )}
      </Dialog>

      {/* Create / Edit Zone Dialog */}
      <Dialog
        open={zoneDialogOpen}
        onClose={() => setZoneDialogOpen(false)}
        title={editingZone ? "Edit Zone" : "Add Zone"}
        description={
          editingZone
            ? `Update details for ${editingZone.name}`
            : "Create a new greenhouse or storage zone for RFID access control."
        }
      >
        <form onSubmit={handleSaveZone} className="space-y-4">
          <div>
            <label className="mb-1 block text-xs font-medium text-inkMuted">
              Zone Name <span className="text-critical">*</span>
            </label>
            <Input
              value={zoneName}
              onChange={(e) => setZoneName(e.target.value)}
              placeholder="e.g., Greenhouse A"
              autoFocus
            />
          </div>

          <div>
            <label className="mb-1 block text-xs font-medium text-inkMuted">
              Description (optional)
            </label>
            <Input
              value={zoneDescription}
              onChange={(e) => setZoneDescription(e.target.value)}
              placeholder="e.g., Tomato hydroponic bay"
            />
          </div>

          <div className="flex items-center justify-between rounded-lg border border-hairline bg-canvas px-3 py-2.5">
            <div>
              <div className="text-sm font-medium text-ink">Active Zone</div>
              <div className="text-xs text-inkMuted">
                Inactive zones are marked in tag permission checklists.
              </div>
            </div>
            <Switch checked={zoneIsActive} onCheckedChange={setZoneIsActive} />
          </div>

          {zoneFormError && (
            <div className="rounded-lg bg-criticalSoft px-3 py-2 text-xs text-critical">
              {zoneFormError}
            </div>
          )}

          <div className="flex justify-end gap-2 pt-2">
            <Button
              type="button"
              variant="outline"
              onClick={() => setZoneDialogOpen(false)}
              disabled={zoneSaving}
            >
              Cancel
            </Button>
            <Button type="submit" disabled={zoneSaving}>
              {zoneSaving ? "Saving..." : editingZone ? "Save Changes" : "Create Zone"}
            </Button>
          </div>
        </form>
      </Dialog>

      {/* Delete Zone Confirmation Dialog */}
      <Dialog
        open={Boolean(deletingZone)}
        onClose={() => setDeletingZone(null)}
        title="Delete Zone"
        description={
          deletingZone ? `Confirm removal of zone "${deletingZone.name}"` : undefined
        }
      >
        {deletingZone && (
          <div className="space-y-4">
            {cardsReferencingDeletingZone.length > 0 ? (
              <div className="rounded-lg border border-warning/40 bg-warningSoft p-3 text-sm text-ink">
                <p className="font-semibold text-warning">
                  Warning: {cardsReferencingDeletingZone.length} RFID card
                  {cardsReferencingDeletingZone.length === 1 ? " is" : "s are"} currently assigned
                  to this zone.
                </p>
                <p className="mt-1 text-xs text-inkMuted">
                  Deleting this zone will also remove it from{" "}
                  <code className="font-mono">allowed_zones</code> on those cards to prevent
                  orphaned references.
                </p>
              </div>
            ) : (
              <p className="text-sm text-inkMuted">
                Are you sure you want to permanently delete{" "}
                <span className="font-semibold text-ink">{deletingZone.name}</span>?
              </p>
            )}

            <div className="flex justify-end gap-2">
              <Button
                variant="outline"
                onClick={() => setDeletingZone(null)}
                disabled={zoneDeletingBusy}
              >
                Cancel
              </Button>
              <Button
                variant="destructive"
                onClick={handleConfirmDeleteZone}
                disabled={zoneDeletingBusy}
              >
                {zoneDeletingBusy ? "Deleting..." : "Delete Zone"}
              </Button>
            </div>
          </div>
        )}
      </Dialog>
    </div>
  );
};
