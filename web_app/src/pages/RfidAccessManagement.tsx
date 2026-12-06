import React, { useEffect, useMemo, useState } from "react";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { onValue, ref, remove, set, update } from "firebase/database";
import {
  CreditCard,
  Edit3,
  MapPin,
  Plus,
  ShieldAlert,
  ShieldCheck,
  Sprout,
  Trash2,
} from "lucide-react";
import { isFirebaseConfigured, rtdb } from "@/firebase/config";
import {
  deleteZoneFromBackendApi,
  fetchLiveSnapshotApi,
  fetchPlantProfilesApi,
  syncZoneToBackendApi,
} from "@/services/api";
import type { AccessZone, PlantProfile, RfidCard, RfidCardStatus } from "@/types/greencare";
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
  const [activeTab, setActiveTab] = useState<ActiveTab>(
    isFirebaseConfigured && rtdb ? "cards" : "zones"
  );
  const [cardsMap, setCardsMap] = useState<Record<string, RfidCard>>({});
  const [zonesMap, setZonesMap] = useState<Record<string, AccessZone>>({});
  const [loading, setLoading] = useState(true);
  const [actionError, setActionError] = useState<string | null>(null);

  // Cards filters & dialogs
  const [statusFilter, setStatusFilter] = useState<StatusFilter>("ALL");
  const [editingCard, setEditingCard] = useState<RfidCard | null>(null);
  const [deletingCard, setDeletingCard] = useState<RfidCard | null>(null);
  const [cardMutationBusy, setCardMutationBusy] = useState(false);

  // Zones dialogs & form state
  const [zoneDialogOpen, setZoneDialogOpen] = useState(false);
  const [editingZone, setEditingZone] = useState<AccessZone | null>(null);
  const [zoneName, setZoneName] = useState("");
  const [zoneDescription, setZoneDescription] = useState("");
  const [zoneSpecies, setZoneSpecies] = useState("Tomato");
  const [zoneCustomSpecies, setZoneCustomSpecies] = useState("");
  const [zonePlantCount, setZonePlantCount] = useState("10");
  const [zoneGrowthStage, setZoneGrowthStage] = useState<"CHILD" | "ADULT">("CHILD");
  const [zoneIsActive, setZoneIsActive] = useState(true);
  const [zoneFormError, setZoneFormError] = useState<string | null>(null);
  const [zoneSaving, setZoneSaving] = useState(false);
  const [deletingZone, setDeletingZone] = useState<AccessZone | null>(null);
  const [zoneDeletingBusy, setZoneDeletingBusy] = useState(false);

  const { data: plantProfilesResp } = useQuery({
    queryKey: ["plant-profiles"],
    queryFn: fetchPlantProfilesApi,
  });

  const { data: backendLiveSnapshot } = useQuery({
    queryKey: ["live-telemetry"],
    queryFn: fetchLiveSnapshotApi,
  });

  const plantProfiles = useMemo<PlantProfile[]>(() => {
    return plantProfilesResp?.items || [];
  }, [plantProfilesResp]);

  const plantProfileByName = useMemo(() => {
    const map = new Map<string, PlantProfile>();
    for (const p of plantProfiles) {
      map.set(p.name.toLowerCase(), p);
      map.set(p.id.toLowerCase(), p);
    }
    return map;
  }, [plantProfiles]);

  const findPlantProfile = (raw?: string): PlantProfile | undefined => {
    if (!raw) return undefined;
    const cleaned = raw.replace(/\([^)]*\)/g, "").trim().toLowerCase();
    const direct = plantProfileByName.get(cleaned) || plantProfileByName.get(cleaned.replace(/\s+/g, "_"));
    if (direct) return direct;
    for (const p of plantProfiles) {
      if (cleaned.includes(p.name.toLowerCase()) || p.name.toLowerCase().includes(cleaned)) {
        return p;
      }
    }
    if (cleaned.includes("tomate")) return plantProfileByName.get("tomato");
    if (cleaned.includes("basilic")) return plantProfileByName.get("basil");
    if (cleaned.includes("laitue")) return plantProfileByName.get("lettuce");
    if (cleaned.includes("fraise")) return plantProfileByName.get("strawberry");
    if (cleaned.includes("poivron") || cleaned.includes("pepper")) return plantProfileByName.get("bell_pepper");
    return undefined;
  };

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
    if (isFirebaseConfigured && rtdb) {
      return Object.entries(zonesMap)
        .map(([id, z]) => ({
          ...z,
          id: z.id || z.live?.zone_id || id,
          name: z.name || z.live?.zone_name || id,
          species: z.species || "Tomato",
          plant_count: Number(z.plant_count ?? 10),
          growth_stage: (z.growth_stage === "ADULT" ? "ADULT" : "CHILD") as "CHILD" | "ADULT",
          is_active: z.is_active ?? true,
          created_at: z.created_at || z.live?.last_updated || 0,
          updated_at: z.updated_at || z.live?.last_updated || 0,
        }))
        .sort((a, b) => a.id.localeCompare(b.id));
    }
    return (backendLiveSnapshot?.zones || [])
      .map((z) => ({
        id: z.id,
        name: z.name,
        description: z.location,
        species: z.species_name || z.species || "Tomato",
        plant_count: Number(z.plant_count ?? 10),
        growth_stage: z.growth_stage || "CHILD",
        is_active: true,
        created_at: z.created_at * 1000,
        updated_at: z.created_at * 1000,
      }))
      .sort((a, b) => a.id.localeCompare(b.id));
  }, [zonesMap, backendLiveSnapshot]);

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
    if (statusFilter === "ALL") return cards;
    return cards.filter((card) => card.status === statusFilter);
  }, [cards, statusFilter]);

  // Card actions
  const handleAuthorizeCard = async (card: RfidCard) => {
    if (!rtdb) return;
    setActionError(null);
    setCardMutationBusy(true);
    try {
      await update(ref(rtdb, `greencare/rfid_cards/${card.uid}`), {
        status: "AUTHORIZED",
        allowed_zones: null,
      });
    } catch (err) {
      setActionError(err instanceof Error ? err.message : "Failed to grant access.");
    } finally {
      setCardMutationBusy(false);
    }
  };

  const handleBlockCard = async (card: RfidCard) => {
    if (!rtdb) return;
    setActionError(null);
    setCardMutationBusy(true);
    try {
      await update(ref(rtdb, `greencare/rfid_cards/${card.uid}`), {
        status: "BLOCKED",
        allowed_zones: null,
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
    setZoneSpecies(plantProfiles[0]?.name || "Tomato");
    setZoneCustomSpecies("");
    setZonePlantCount("10");
    setZoneGrowthStage("CHILD");
    setZoneIsActive(true);
    setZoneFormError(null);
    setZoneDialogOpen(true);
  };

  const openEditZone = (zone: AccessZone) => {
    setEditingZone(zone);
    setZoneName(zone.name);
    setZoneDescription(zone.description || "");
    const matchedProfile = findPlantProfile(zone.species);
    if (matchedProfile) {
      setZoneSpecies(matchedProfile.name);
      setZoneCustomSpecies("");
    } else if (zone.species && zone.species !== "Mixed") {
      setZoneSpecies("__custom__");
      setZoneCustomSpecies(zone.species);
    } else {
      setZoneSpecies(plantProfiles[0]?.name || "Tomato");
      setZoneCustomSpecies("");
    }
    setZonePlantCount(String(zone.plant_count ?? 10));
    setZoneGrowthStage(zone.growth_stage === "ADULT" ? "ADULT" : "CHILD");
    setZoneIsActive(zone.is_active ?? true);
    setZoneFormError(null);
    setZoneDialogOpen(true);
  };

  const resolvedZoneSpecies =
    zoneSpecies === "__custom__" ? zoneCustomSpecies.trim() : zoneSpecies.trim();
  const selectedPlantProfile = findPlantProfile(resolvedZoneSpecies);

  const handleSaveZone = async (e: React.FormEvent) => {
    e.preventDefault();
    const trimmedName = zoneName.trim();
    if (!trimmedName) {
      setZoneFormError("Zone name is required.");
      return;
    }
    const finalSpecies = resolvedZoneSpecies;
    if (!finalSpecies) {
      setZoneFormError("Plant type is required.");
      return;
    }
    const parsedPlantCount = Number.parseInt(zonePlantCount, 10);
    if (!Number.isFinite(parsedPlantCount) || parsedPlantCount < 1 || parsedPlantCount > 5000) {
      setZoneFormError("Number of plants must be between 1 and 5000.");
      return;
    }

    setZoneSaving(true);
    setZoneFormError(null);
    setActionError(null);
    try {
      const now = Date.now();
      const trimmedDesc = zoneDescription.trim();

      if (editingZone) {
        if (isFirebaseConfigured && rtdb) {
          await update(ref(rtdb, `greencare/zones/${editingZone.id}`), {
            name: trimmedName,
            description: trimmedDesc || null,
            species: finalSpecies,
            plant_count: parsedPlantCount,
            growth_stage: zoneGrowthStage,
            is_active: zoneIsActive,
            updated_at: now,
            "live/zone_id": editingZone.id,
            "live/zone_name": trimmedName,
          });
        }
        await syncZoneToBackendApi(editingZone.id, {
          name: trimmedName,
          description: trimmedDesc,
          species: finalSpecies,
          plant_count: parsedPlantCount,
          growth_stage: zoneGrowthStage,
          is_active: zoneIsActive,
        });
      } else {
        const maxZoneNum = zones.reduce((max, z) => {
          const match = /^zone_(\d+)$/.exec(z.id);
          return match ? Math.max(max, Number(match[1])) : max;
        }, 0);
        const zoneId = `zone_${maxZoneNum + 1}`;
        if (isFirebaseConfigured && rtdb) {
          await set(ref(rtdb, `greencare/zones/${zoneId}`), {
            id: zoneId,
            name: trimmedName,
            ...(trimmedDesc ? { description: trimmedDesc } : {}),
            species: finalSpecies,
            plant_count: parsedPlantCount,
            growth_stage: zoneGrowthStage,
            is_active: zoneIsActive,
            created_at: now,
            updated_at: now,
            live: {
              zone_id: zoneId,
              zone_name: trimmedName,
              sensors: {
                temperature_c: 24.0,
                humidity_percent: 62,
                soil_moisture_raw: 1500,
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
            actuator_modes: {
              pump: "AUTO",
              fan: "AUTO",
              light: "AUTO",
              rain_shelter: "AUTO",
            },
          });
        }
        await syncZoneToBackendApi(zoneId, {
          name: trimmedName,
          description: trimmedDesc,
          species: finalSpecies,
          plant_count: parsedPlantCount,
          growth_stage: zoneGrowthStage,
          is_active: zoneIsActive,
        });
      }
      await queryClient.invalidateQueries({ queryKey: ["live-telemetry"] });
      await queryClient.invalidateQueries({ queryKey: ["plant-profiles"] });
      setZoneDialogOpen(false);
    } catch (err) {
      setZoneFormError(err instanceof Error ? err.message : "Failed to save zone.");
    } finally {
      setZoneSaving(false);
    }
  };

  const handleToggleZoneActive = async (zone: AccessZone, nextActive: boolean) => {
    setActionError(null);
    try {
      if (isFirebaseConfigured && rtdb) {
        await update(ref(rtdb, `greencare/zones/${zone.id}`), {
          is_active: nextActive,
          updated_at: Date.now(),
        });
      }
      await syncZoneToBackendApi(zone.id, {
        name: zone.name,
        description: zone.description,
        species: zone.species,
        plant_count: zone.plant_count,
        growth_stage: zone.growth_stage,
        is_active: nextActive,
      });
      await queryClient.invalidateQueries({ queryKey: ["live-telemetry"] });
    } catch (err) {
      setActionError(err instanceof Error ? err.message : "Failed to update zone status.");
    }
  };

  const handleConfirmDeleteZone = async () => {
    if (!deletingZone) return;
    setZoneDeletingBusy(true);
    setActionError(null);
    try {
      if (isFirebaseConfigured && rtdb) {
        await remove(ref(rtdb, `greencare/zones/${deletingZone.id}`));
      }
      await deleteZoneFromBackendApi(deletingZone.id);
      await queryClient.invalidateQueries({ queryKey: ["live-telemetry"] });
      setDeletingZone(null);
    } catch (err) {
      setActionError(err instanceof Error ? err.message : "Failed to delete zone.");
    } finally {
      setZoneDeletingBusy(false);
    }
  };

  const firebaseUnavailableForCards = !isFirebaseConfigured || !rtdb;

  return (
    <div className="space-y-6">
      {/* Header */}
      <div className="flex flex-col gap-4 sm:flex-row sm:items-center sm:justify-between">
        <div>
          <h1 className="text-2xl font-bold tracking-tight">RFID Access &amp; Zone Management</h1>
          <p className="text-sm text-inkMuted">
            Manage farm-wide RFID tag access in real time and configure greenhouse zones.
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
      ) : activeTab === "cards" && firebaseUnavailableForCards ? (
        <Card>
          <CardHeader>
            <CardTitle>Firebase Realtime Database Not Configured</CardTitle>
            <CardDescription>
              Configure `VITE_FIREBASE_API_KEY`, `VITE_FIREBASE_PROJECT_ID`, and
              `VITE_FIREBASE_DATABASE_URL` in your environment to manage live RFID cards. You can
              still manage greenhouse zones in the Zones tab.
            </CardDescription>
          </CardHeader>
        </Card>
      ) : activeTab === "cards" ? (
        <Card>
          <CardHeader className="flex flex-col gap-4 sm:flex-row sm:items-center sm:justify-between">
            <div>
              <CardTitle>Farm RFID Cards Registry</CardTitle>
              <CardDescription>
                Farm-wide access control. Authorized tags can access the entire farm.
              </CardDescription>
            </div>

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
          </CardHeader>

          <CardContent className="p-0">
            <Table>
              <TableHeader>
                <TableRow>
                  <TableHead>UID</TableHead>
                  <TableHead>Assigned Person / Label</TableHead>
                  <TableHead>Status</TableHead>
                  <TableHead>Access Scope</TableHead>
                  <TableHead>Last Seen</TableHead>
                  <TableHead className="text-right">Actions</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {filteredCards.length === 0 ? (
                  <TableRow>
                    <TableCell colSpan={6} className="py-8 text-center text-sm text-inkMuted">
                      {cards.length === 0
                        ? "No RFID cards recorded yet. Scan a tag at the farm reader to begin."
                        : "No RFID cards match the selected filter."}
                    </TableCell>
                  </TableRow>
                ) : (
                  filteredCards.map((card) => (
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
                        <Badge variant={card.status === "AUTHORIZED" ? "default" : "secondary"}>
                          {card.status === "AUTHORIZED" ? "Full Farm" : "Denied"}
                        </Badge>
                      </TableCell>
                      <TableCell className="text-xs text-inkMuted">
                        {formatMsTime(card.last_seen)}
                      </TableCell>
                      <TableCell className="text-right">
                        <div className="inline-flex items-center gap-1.5">
                          {card.status !== "AUTHORIZED" && (
                            <Button
                              size="sm"
                              onClick={() => handleAuthorizeCard(card)}
                              disabled={cardMutationBusy}
                              className="h-8 gap-1 px-2.5 text-xs"
                            >
                              <ShieldCheck className="h-3.5 w-3.5" />
                              Grant Access
                            </Button>
                          )}
                          <Button
                            size="sm"
                            variant="outline"
                            onClick={() => setEditingCard(card)}
                            className="h-8 gap-1 px-2.5 text-xs"
                          >
                            <Edit3 className="h-3.5 w-3.5" />
                            Edit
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
                  ))
                )}
              </TableBody>
            </Table>
          </CardContent>
        </Card>
      ) : (
        <Card>
          <CardHeader className="flex flex-row items-center justify-between">
            <div>
              <CardTitle>Greenhouse Zones</CardTitle>
              <CardDescription>
                Manage greenhouse zones monitored in Live Supervision.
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
                  <TableHead>Zone ID</TableHead>
                  <TableHead>Zone Name</TableHead>
                  <TableHead>Plant Type</TableHead>
                  <TableHead>Plants</TableHead>
                  <TableHead>Description</TableHead>
                  <TableHead>Status</TableHead>
                  <TableHead className="text-right">Actions</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {zones.length === 0 ? (
                  <TableRow>
                    <TableCell colSpan={7} className="py-8 text-center text-sm text-inkMuted">
                      No zones created yet. Click &ldquo;Add Zone&rdquo; to create your first zone.
                    </TableCell>
                  </TableRow>
                ) : (
                  zones.map((zone) => {
                    const prof = findPlantProfile(zone.species);
                    return (
                    <TableRow key={zone.id}>
                      <TableCell>
                        <code className="rounded bg-surfaceMuted px-2 py-0.5 font-mono text-xs font-semibold text-ink">
                          {zone.id}
                        </code>
                      </TableCell>
                      <TableCell className="font-medium text-ink">{zone.name}</TableCell>
                      <TableCell>
                        <div className="flex flex-col gap-0.5">
                          <span className="inline-flex items-center gap-1.5 text-sm font-medium text-ink">
                            <Sprout className="h-3.5 w-3.5 text-accent" />
                            {prof?.name || zone.species || "Tomato"}
                          </span>
                          {prof && (
                            <span className="font-mono text-[11px] text-inkMuted">
                              Child {prof.child.water_ml_per_plant.toFixed(0)} mL · Adult{" "}
                              {prof.adult.water_ml_per_plant.toFixed(0)} mL
                            </span>
                          )}
                        </div>
                      </TableCell>
                      <TableCell>
                        <div className="flex items-center gap-2">
                          <span className="font-mono text-sm font-semibold text-ink">
                            {zone.plant_count ?? 10}
                          </span>
                          <Badge variant="secondary" className="text-[10px]">
                            {zone.growth_stage || "CHILD"}
                          </Badge>
                        </div>
                      </TableCell>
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
            : "Create a new greenhouse zone for monitoring and control."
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
              placeholder="e.g., Zone 5"
              autoFocus
            />
          </div>

          <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
            <div>
              <label className="mb-1 block text-xs font-medium text-inkMuted">
                Plant Type <span className="text-critical">*</span>
              </label>
              <Select
                value={zoneSpecies}
                onChange={(e) => setZoneSpecies(e.target.value)}
                aria-label="Plant type"
              >
                {(plantProfiles.length > 0
                  ? plantProfiles.map((p) => p.name)
                  : ["Tomato", "Basil", "Lettuce", "Strawberry", "Bell Pepper", "Corn", "Cassava"]
                ).map((plantName) => (
                  <option key={plantName} value={plantName}>
                    {plantName}
                  </option>
                ))}
                <option value="__custom__">Other (custom type)...</option>
              </Select>
            </div>

            <div>
              <label className="mb-1 block text-xs font-medium text-inkMuted">
                Number of Plants <span className="text-critical">*</span>
              </label>
              <Input
                type="number"
                min={1}
                max={5000}
                value={zonePlantCount}
                onChange={(e) => setZonePlantCount(e.target.value)}
                placeholder="e.g., 12"
              />
            </div>
          </div>

          {zoneSpecies === "__custom__" && (
            <div>
              <label className="mb-1 block text-xs font-medium text-inkMuted">
                Custom Plant Type <span className="text-critical">*</span>
              </label>
              <Input
                value={zoneCustomSpecies}
                onChange={(e) => setZoneCustomSpecies(e.target.value)}
                placeholder="e.g., Spinach"
              />
            </div>
          )}

          <div>
            <label className="mb-1 block text-xs font-medium text-inkMuted">
              Growth Stage
            </label>
            <Select
              value={zoneGrowthStage}
              onChange={(e) => setZoneGrowthStage(e.target.value as "CHILD" | "ADULT")}
              aria-label="Growth stage"
            >
              <option value="CHILD">CHILD (Seedling)</option>
              <option value="ADULT">ADULT (Mature)</option>
            </Select>
          </div>

          {selectedPlantProfile && (
            <div className="rounded-lg border border-hairline bg-canvas p-3 text-xs space-y-2">
              <div className="font-medium text-ink">
                Agronomic Profile: {selectedPlantProfile.name}
              </div>
              <div className="grid grid-cols-2 gap-2.5 text-[11px] text-inkMuted">
                <div className="rounded-md border border-hairline/70 bg-surface px-2.5 py-2">
                  <div className="mb-0.5 font-semibold text-ink">Child (Seedling)</div>
                  <div className="font-mono leading-relaxed">
                    {selectedPlantProfile.child.water_ml_per_plant.toFixed(0)} mL/plant ·{" "}
                    <span className="whitespace-nowrap">
                      {selectedPlantProfile.child.optimal_moisture_min}–
                      {selectedPlantProfile.child.optimal_moisture_max}%
                    </span>{" "}
                    · {selectedPlantProfile.child.photoperiod_hours}h LED
                  </div>
                </div>
                <div className="rounded-md border border-hairline/70 bg-surface px-2.5 py-2">
                  <div className="mb-0.5 font-semibold text-ink">Adult (Mature)</div>
                  <div className="font-mono leading-relaxed">
                    {selectedPlantProfile.adult.water_ml_per_plant.toFixed(0)} mL/plant ·{" "}
                    <span className="whitespace-nowrap">
                      {selectedPlantProfile.adult.optimal_moisture_min}–
                      {selectedPlantProfile.adult.optimal_moisture_max}%
                    </span>{" "}
                    · {selectedPlantProfile.adult.photoperiod_hours}h LED
                  </div>
                </div>
              </div>
            </div>
          )}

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
                Toggle whether this greenhouse zone is active.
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
            <p className="text-sm text-inkMuted">
              Are you sure you want to permanently delete{" "}
              <span className="font-semibold text-ink">{deletingZone.name}</span>?
            </p>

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
