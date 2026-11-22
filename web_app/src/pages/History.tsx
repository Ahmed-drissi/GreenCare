import React, { useMemo, useState } from "react";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { collection, getDocs, limit as fsLimit, orderBy, query as fsQuery, where } from "firebase/firestore";
import { Archive, Download, RefreshCw } from "lucide-react";
import { firestore, isFirebaseConfigured } from "@/firebase/config";
import {
  exportTelemetryCsvApi,
  fetchLiveSnapshotApi,
  fetchTelemetryHistoryApi,
  getApiErrorMessage,
  triggerManualArchiveApi,
} from "@/services/api";
import type { TelemetryHistoryRecord } from "@/types/greencare";
import { SENSOR_SERIES, TelemetryChart, type SensorKey } from "@/components/TelemetryChart";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Select } from "@/components/ui/select";
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from "@/components/ui/table";
import { cn, formatUnixTime } from "@/lib/utils";

function toLocalDateTimeInput(unixSeconds: number): string {
  const d = new Date(unixSeconds * 1000);
  const pad = (n: number) => String(n).padStart(2, "0");
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(d.getHours())}:${pad(d.getMinutes())}`;
}

export const History: React.FC = () => {
  const queryClient = useQueryClient();
  const [zoneId, setZoneId] = useState("zone_1");
  const [presetHours, setPresetHours] = useState<number>(48);
  const [startDate, setStartDate] = useState(() =>
    toLocalDateTimeInput(Math.floor(Date.now() / 1000) - 48 * 3600)
  );
  const [endDate, setEndDate] = useState(() => toLocalDateTimeInput(Math.floor(Date.now() / 1000)));
  const [activeSensors, setActiveSensors] = useState<SensorKey[]>([
    "soil_moisture",
    "temperature",
    "air_humidity",
  ]);
  const [page, setPage] = useState(0);
  const [statusMsg, setStatusMsg] = useState<string | null>(null);
  const [exporting, setExporting] = useState(false);
  const [archiving, setArchiving] = useState(false);

  const { data: liveMeta } = useQuery({
    queryKey: ["live-telemetry"],
    queryFn: fetchLiveSnapshotApi,
  });

  const startIso = startDate ? new Date(startDate).toISOString() : undefined;
  const endIso = endDate ? new Date(endDate).toISOString() : undefined;

  const { data: historyData, isLoading, error } = useQuery({
    queryKey: ["telemetry-history", zoneId, startIso, endIso],
    queryFn: async () => {
      if (isFirebaseConfigured && firestore) {
        try {
          const startTs = startDate ? Math.floor(new Date(startDate).getTime() / 1000) : 0;
          const endTs = endDate ? Math.floor(new Date(endDate).getTime() / 1000) : Math.floor(Date.now() / 1000);
          const q = fsQuery(
            collection(firestore, "telemetry_history"),
            where("zone_id", "==", zoneId),
            where("timestamp", ">=", startTs),
            where("timestamp", "<=", endTs),
            orderBy("timestamp", "asc"),
            fsLimit(500)
          );
          const snap = await getDocs(q);
          const items = snap.docs.map((d) => d.data() as TelemetryHistoryRecord);
          return { count: items.length, items };
        } catch {
          // Fallback to FastAPI endpoint if composite index is still building
        }
      }
      return fetchTelemetryHistoryApi({
        zone_id: zoneId,
        start_date: startIso,
        end_date: endIso,
        limit: 500,
      });
    },
  });

  const records = historyData?.items || [];

  const applyPreset = (hours: number) => {
    const now = Math.floor(Date.now() / 1000);
    setPresetHours(hours);
    setStartDate(toLocalDateTimeInput(now - hours * 3600));
    setEndDate(toLocalDateTimeInput(now));
    setPage(0);
  };

  const toggleSensor = (key: SensorKey) => {
    setActiveSensors((prev) => {
      if (prev.includes(key)) {
        return prev.length > 1 ? prev.filter((k) => k !== key) : prev;
      }
      return [...prev, key];
    });
  };

  const stats = useMemo(() => {
    return activeSensors.map((key) => {
      const cfg = SENSOR_SERIES[key];
      const vals = records.map((r) => Number(r[key])).filter((v) => !Number.isNaN(v));
      if (vals.length === 0) {
        return { key, ...cfg, min: "--", avg: "--", max: "--" };
      }
      const min = Math.min(...vals);
      const max = Math.max(...vals);
      const avg = vals.reduce((a, b) => a + b, 0) / vals.length;
      return {
        key,
        ...cfg,
        min: min.toFixed(1),
        avg: avg.toFixed(1),
        max: max.toFixed(1),
      };
    });
  }, [records, activeSensors]);

  const handleExportCsv = async () => {
    setExporting(true);
    setStatusMsg(null);
    try {
      let blob: Blob;
      if (isFirebaseConfigured && firestore) {
        const headers = [
          "zone_id",
          "timestamp",
          "iso_time",
          "soil_moisture",
          "temperature",
          "air_humidity",
          "luminosity",
          "water_tank_level",
          "co_level",
          "rain",
        ];
        const lines = [headers.join(",")];
        for (const r of records) {
          lines.push(
            [
              r.zone_id,
              r.timestamp,
              new Date(r.timestamp * 1000).toISOString(),
              r.soil_moisture,
              r.temperature,
              r.air_humidity,
              r.luminosity,
              r.water_tank_level,
              r.co_level,
              r.rain,
            ].join(",")
          );
        }
        blob = new Blob([lines.join("\n")], { type: "text/csv;charset=utf-8;" });
      } else {
        blob = await exportTelemetryCsvApi({
          zone_id: zoneId,
          start_date: startIso,
          end_date: endIso,
          limit: 2000,
        });
      }
      const url = URL.createObjectURL(blob);
      const link = document.createElement("a");
      link.href = url;
      link.download = `greencare_${zoneId}_telemetry.csv`;
      document.body.appendChild(link);
      link.click();
      link.remove();
      URL.revokeObjectURL(url);
      setStatusMsg(`Exported ${records.length} telemetry records to CSV.`);
    } catch (err) {
      setStatusMsg(`Export failed: ${getApiErrorMessage(err)}`);
    } finally {
      setExporting(false);
    }
  };

  const handleArchiveNow = async () => {
    setArchiving(true);
    setStatusMsg(null);
    try {
      const res = await triggerManualArchiveApi();
      const now = Math.floor(Date.now() / 1000);
      setEndDate(toLocalDateTimeInput(now + 60));
      await queryClient.invalidateQueries({ queryKey: ["telemetry-history"] });
      setStatusMsg(`Archived ${res.archived_count} live zone snapshots into telemetry_history.`);
    } catch (err) {
      setStatusMsg(`Archive failed: ${getApiErrorMessage(err)}`);
    } finally {
      setArchiving(false);
    }
  };

  const pageSize = 15;
  const reversedRecords = useMemo(() => [...records].reverse(), [records]);
  const totalPages = Math.max(1, Math.ceil(reversedRecords.length / pageSize));
  const pagedRecords = reversedRecords.slice(page * pageSize, (page + 1) * pageSize);

  return (
    <div className="space-y-6">
      <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
        <div>
          <h1 className="text-2xl font-bold tracking-tight text-ink">
            Historical Supervision & Export
          </h1>
          <p className="text-sm text-inkMuted">
            Inspect 15-minute archived Firestore curves, analyze zone trends, and export CSV datasets.
          </p>
        </div>
        <div className="flex flex-wrap gap-2">
          <Button variant="outline" onClick={handleArchiveNow} disabled={archiving}>
            <Archive className="h-4 w-4" />
            {archiving ? "Archiving..." : "Archive Snapshot Now"}
          </Button>
          <Button onClick={handleExportCsv} disabled={exporting || records.length === 0}>
            <Download className="h-4 w-4" />
            {exporting ? "Exporting..." : "Export CSV"}
          </Button>
        </div>
      </div>

      {statusMsg && (
        <div className="rounded-lg border border-accent/30 bg-accentSoft px-4 py-2.5 text-xs font-medium text-accent">
          {statusMsg}
        </div>
      )}

      {/* Filter Toolbar */}
      <Card>
        <CardContent className="space-y-4 p-5 pt-5">
          <div className="grid grid-cols-1 gap-4 md:grid-cols-4">
            <div className="space-y-1.5">
              <label className="block text-xs font-semibold uppercase tracking-wider text-inkMuted">
                Greenhouse Zone
              </label>
              <Select
                value={zoneId}
                onChange={(e) => {
                  setZoneId(e.target.value);
                  setPage(0);
                }}
              >
                {(liveMeta?.zones || [
                  { id: "zone_1", name: "Zone A — Tomates" },
                  { id: "zone_2", name: "Zone B — Basilic" },
                  { id: "zone_3", name: "Zone C — Laitue" },
                  { id: "zone_4", name: "Zone D — Fraises" },
                ]).map((z) => (
                  <option key={z.id} value={z.id}>
                    {z.name}
                  </option>
                ))}
              </Select>
            </div>

            <div className="space-y-1.5">
              <label className="block text-xs font-semibold uppercase tracking-wider text-inkMuted">
                Start Date / Time
              </label>
              <Input
                type="datetime-local"
                value={startDate}
                onChange={(e) => {
                  setPresetHours(0);
                  setStartDate(e.target.value);
                  setPage(0);
                }}
              />
            </div>

            <div className="space-y-1.5">
              <label className="block text-xs font-semibold uppercase tracking-wider text-inkMuted">
                End Date / Time
              </label>
              <Input
                type="datetime-local"
                value={endDate}
                onChange={(e) => {
                  setPresetHours(0);
                  setEndDate(e.target.value);
                  setPage(0);
                }}
              />
            </div>

            <div className="space-y-1.5">
              <label className="block text-xs font-semibold uppercase tracking-wider text-inkMuted">
                Quick Range
              </label>
              <div className="flex gap-2">
                {[24, 48, 168].map((h) => (
                  <Button
                    key={h}
                    type="button"
                    size="default"
                    variant={presetHours === h ? "default" : "outline"}
                    onClick={() => applyPreset(h)}
                    className="flex-1 font-mono text-xs"
                  >
                    {h === 168 ? "7d" : `${h}h`}
                  </Button>
                ))}
              </div>
            </div>
          </div>

          <div className="flex flex-wrap items-center gap-2 border-t border-hairline pt-3">
            <span className="mr-1 text-xs font-semibold uppercase tracking-wider text-inkMuted">
              Sensor Channels:
            </span>
            {(Object.keys(SENSOR_SERIES) as SensorKey[]).map((key) => {
              const cfg = SENSOR_SERIES[key];
              const active = activeSensors.includes(key);
              return (
                <button
                  key={key}
                  type="button"
                  onClick={() => toggleSensor(key)}
                  className={cn(
                    "inline-flex items-center gap-2 rounded-full border px-3 py-1 text-xs font-medium transition-colors",
                    active
                      ? "border-accent bg-accentSoft text-ink"
                      : "border-hairline bg-canvas text-inkMuted hover:bg-surfaceMuted"
                  )}
                >
                  <span
                    className="h-2.5 w-2.5 rounded-full"
                    style={{ backgroundColor: cfg.color }}
                  />
                  {cfg.label}
                </button>
              );
            })}
          </div>
        </CardContent>
      </Card>

      {/* Statistical Summary */}
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-3">
        {stats.map((s) => (
          <div
            key={s.key}
            className="flex items-center justify-between rounded-xl border border-hairline bg-surface px-4 py-3"
          >
            <div>
              <div className="flex items-center gap-2 text-xs font-semibold text-inkMuted">
                <span className="h-2.5 w-2.5 rounded-full" style={{ backgroundColor: s.color }} />
                {s.label} ({s.unit})
              </div>
              <div className="mt-1 font-mono text-lg font-bold text-ink tabular-nums">
                Avg {s.avg}
              </div>
            </div>
            <div className="text-right font-mono text-xs text-inkMuted tabular-nums">
              <div>Min: {s.min}</div>
              <div>Max: {s.max}</div>
            </div>
          </div>
        ))}
      </div>

      {/* Multi-axis Recharts Line Graph */}
      <Card>
        <CardHeader className="flex flex-row items-center justify-between">
          <div>
            <CardTitle>Telemetry Curve ({records.length} samples)</CardTitle>
            <CardDescription>
              Multi-axis chart combining %/°C metrics (left axis) and Lux/ppm metrics (right axis).
            </CardDescription>
          </div>
          {isLoading && <RefreshCw className="h-4 w-4 animate-spin text-inkMuted" />}
        </CardHeader>
        <CardContent>
          {error ? (
            <div className="text-sm text-critical">{getApiErrorMessage(error)}</div>
          ) : (
            <TelemetryChart data={records} activeSensors={activeSensors} />
          )}
        </CardContent>
      </Card>

      {/* Data Preview Table */}
      <Card>
        <CardHeader className="flex flex-row items-center justify-between">
          <div>
            <CardTitle>Archived Records</CardTitle>
            <CardDescription>Latest snapshots sorted newest first</CardDescription>
          </div>
          <div className="flex items-center gap-2 font-mono text-xs text-inkMuted">
            <Button
              variant="outline"
              size="sm"
              disabled={page === 0}
              onClick={() => setPage((p) => Math.max(0, p - 1))}
            >
              Prev
            </Button>
            <span>
              Page {page + 1} / {totalPages}
            </span>
            <Button
              variant="outline"
              size="sm"
              disabled={page + 1 >= totalPages}
              onClick={() => setPage((p) => Math.min(totalPages - 1, p + 1))}
            >
              Next
            </Button>
          </div>
        </CardHeader>
        <CardContent className="p-0">
          <Table>
            <TableHeader>
              <TableRow>
                <TableHead>Timestamp</TableHead>
                <TableHead>Moisture</TableHead>
                <TableHead>Temp</TableHead>
                <TableHead>Humidity</TableHead>
                <TableHead>Luminosity</TableHead>
                <TableHead>Tank</TableHead>
                <TableHead>CO</TableHead>
                <TableHead>Rain</TableHead>
              </TableRow>
            </TableHeader>
            <TableBody>
              {pagedRecords.map((row, idx) => (
                <TableRow key={row.id || `${row.timestamp}_${idx}`}>
                  <TableCell className="font-mono text-xs text-inkMuted tabular-nums">
                    {formatUnixTime(row.timestamp)}
                  </TableCell>
                  <TableCell className="font-mono tabular-nums">
                    {Number(row.soil_moisture).toFixed(1)}%
                  </TableCell>
                  <TableCell className="font-mono tabular-nums">
                    {Number(row.temperature).toFixed(1)}°C
                  </TableCell>
                  <TableCell className="font-mono tabular-nums">
                    {Number(row.air_humidity).toFixed(1)}%
                  </TableCell>
                  <TableCell className="font-mono tabular-nums">
                    {Number(row.luminosity).toFixed(0)} Lux
                  </TableCell>
                  <TableCell className="font-mono tabular-nums">
                    {Number(row.water_tank_level).toFixed(1)}%
                  </TableCell>
                  <TableCell className="font-mono tabular-nums">
                    {Number(row.co_level).toFixed(1)} ppm
                  </TableCell>
                  <TableCell>
                    <Badge variant={row.rain ? "water" : "secondary"}>
                      {row.rain ? "Rain" : "Dry"}
                    </Badge>
                  </TableCell>
                </TableRow>
              ))}
              {pagedRecords.length === 0 && (
                <TableRow>
                  <TableCell colSpan={8} className="py-8 text-center text-inkMuted">
                    No records in selected range.
                  </TableCell>
                </TableRow>
              )}
            </TableBody>
          </Table>
        </CardContent>
      </Card>
    </div>
  );
};
