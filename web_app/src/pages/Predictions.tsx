import React, { useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  Bar,
  CartesianGrid,
  ComposedChart,
  Legend,
  Line,
  ResponsiveContainer,
  Tooltip,
  XAxis,
  YAxis,
} from "recharts";
import {
  AlertTriangle,
  Bug,
  CheckCircle2,
  CloudRain,
  Droplets,
  Play,
  Sparkles,
  ThermometerSun,
} from "lucide-react";
import {
  acknowledgeAnomalyApi,
  createAnomalyApi,
  fetchAnomaliesApi,
  fetchLiveSnapshotApi,
  fetchMlMetricsApi,
  getApiErrorMessage,
  predictWaterNeedApi,
} from "@/services/api";
import type { ActiveAnomaly, WaterPredictionResponse } from "@/types/greencare";
import { Badge } from "@/components/ui/badge";
import { PaginationControls } from "@/components/PaginationControls";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Dialog } from "@/components/ui/dialog";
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
import { formatUnixTime } from "@/lib/utils";

const EDGE_CV_CLASSES = [
  "Tomato_blight_leaf",
  "Tomato_Brown_Spots",
  "Tomato_bacterial_wilt",
  "Tomato_leaf_mosaic_virus",
  "Tomato_leaf_yellow_virus",
  "Corn_Mildew",
  "Corn_Gray_leaf_spot",
  "Cassava_Mosaic",
  "Cassava_Bacterial_Blight",
];

export const Predictions: React.FC = () => {
  const queryClient = useQueryClient();

  // Predictive water-need state
  const [zoneId, setZoneId] = useState("zone_1");
  const [stageOverride, setStageOverride] = useState<"" | "CHILD" | "ADULT">("");
  const [prediction, setPrediction] = useState<WaterPredictionResponse | null>(null);
  const [statusMsg, setStatusMsg] = useState<string | null>(null);

  // Anomaly modals
  const [ackTarget, setAckTarget] = useState<ActiveAnomaly | null>(null);
  const [ackAction, setAckAction] = useState("PRUNED_AND_VENTILATION_INCREASED");
  const [simOpen, setSimOpen] = useState(false);
  const [simClass, setSimClass] = useState(EDGE_CV_CLASSES[0]);
  const [simPlant, setSimPlant] = useState("plant_04");
  const [simConf, setSimConf] = useState("0.93");
  const [alertsPage, setAlertsPage] = useState(0);
  const [alertsPageSize, setAlertsPageSize] = useState(4);
  const [logsPage, setLogsPage] = useState(0);
  const [logsPageSize, setLogsPageSize] = useState(10);

  const { data: liveMeta } = useQuery({
    queryKey: ["live-telemetry"],
    queryFn: fetchLiveSnapshotApi,
  });

  const { data: mlMetrics } = useQuery({
    queryKey: ["ml-metrics"],
    queryFn: fetchMlMetricsApi,
  });

  const { data: anomalyData } = useQuery({
    queryKey: ["anomalies"],
    queryFn: () => fetchAnomaliesApi(),
  });

  const predictMutation = useMutation({
    mutationFn: predictWaterNeedApi,
    onSuccess: (res) => {
      setPrediction(res);
      if (res.execution_result && (res.execution_result as { executed?: boolean }).executed) {
        setStatusMsg(
          `Executed recommended irrigation on ${res.zone_name} (${res.today_recommended_pump_seconds}s).`
        );
        queryClient.invalidateQueries({ queryKey: ["live-telemetry"] });
      } else {
        setStatusMsg(null);
      }
    },
    onError: (err) => setStatusMsg(getApiErrorMessage(err)),
  });

  const ackMutation = useMutation({
    mutationFn: ({ id, action }: { id: string; action: string }) =>
      acknowledgeAnomalyApi(id, action),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ["anomalies"] });
      queryClient.invalidateQueries({ queryKey: ["live-telemetry"] });
      setAckTarget(null);
    },
  });

  const createAnomalyMutation = useMutation({
    mutationFn: createAnomalyApi,
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ["anomalies"] });
      queryClient.invalidateQueries({ queryKey: ["live-telemetry"] });
      setSimOpen(false);
    },
  });

  const runPrediction = (executeNow: boolean) => {
    predictMutation.mutate({
      zone_id: zoneId,
      growth_stage: stageOverride || undefined,
      execute_now: executeNow,
    });
  };

  const activeAlerts = anomalyData?.active_anomalies || [];
  const anomalyLogs = anomalyData?.logs || [];

  const alertsTotalPages = Math.max(1, Math.ceil(activeAlerts.length / alertsPageSize));
  const safeAlertsPage = Math.min(alertsPage, alertsTotalPages - 1);
  const pagedAlerts = activeAlerts.slice(
    safeAlertsPage * alertsPageSize,
    (safeAlertsPage + 1) * alertsPageSize
  );

  const logsTotalPages = Math.max(1, Math.ceil(anomalyLogs.length / logsPageSize));
  const safeLogsPage = Math.min(logsPage, logsTotalPages - 1);
  const pagedLogs = anomalyLogs.slice(
    safeLogsPage * logsPageSize,
    (safeLogsPage + 1) * logsPageSize
  );

  return (
    <div className="space-y-6">
      <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
        <div>
          <h1 className="text-2xl font-bold tracking-tight text-ink">
            ML Predictions & Edge CV Anomalies
          </h1>
          <p className="text-sm text-inkMuted">
            5-day weather-aware water forecasting (FAO-56) and Raspberry Pi leaf disease alerts.
          </p>
        </div>
        <Button variant="outline" onClick={() => setSimOpen(true)}>
          <Bug className="h-4 w-4" />
          Simulate Edge Pi Alert
        </Button>
      </div>

      {statusMsg && (
        <div className="rounded-lg border border-accent/30 bg-accentSoft px-4 py-2.5 text-xs font-medium text-accent">
          {statusMsg}
        </div>
      )}

      {/* Section 1: Predictive Water-Need Engine */}
      <Card>
        <CardHeader>
          <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
            <div>
              <CardTitle className="flex items-center gap-2">
                <Sparkles className="h-5 w-5 text-accent" />
                Predictive Water-Need Engine
              </CardTitle>
              <CardDescription>
                Combines 5-day weather forecasts with live RTDB soil moisture and crop stage.
              </CardDescription>
            </div>
            <div className="flex flex-wrap items-center gap-2">
              <Select
                value={zoneId}
                onChange={(e) => setZoneId(e.target.value)}
                className="w-44"
                aria-label="Target zone"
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
              <Select
                value={stageOverride}
                onChange={(e) => setStageOverride(e.target.value as "" | "CHILD" | "ADULT")}
                className="w-36"
                aria-label="Growth stage override"
              >
                <option value="">Zone Default</option>
                <option value="CHILD">CHILD (16h)</option>
                <option value="ADULT">ADULT (14h)</option>
              </Select>
              <Button onClick={() => runPrediction(false)} disabled={predictMutation.isPending}>
                <Play className="h-4 w-4" />
                {predictMutation.isPending ? "Running..." : "Run Prediction"}
              </Button>
            </div>
          </div>
        </CardHeader>

        <CardContent className="space-y-5">
          {!prediction ? (
            <div className="rounded-xl border border-dashed border-hairline bg-canvas p-8 text-center text-sm text-inkMuted">
              Select a zone and click <strong>Run Prediction</strong> to fetch the 5-day weather
              forecast and compute irrigation requirements (mL/day).
            </div>
          ) : (
            <>
              <div className="flex flex-col gap-4 rounded-xl border border-hairline bg-canvas p-4 lg:flex-row lg:items-center lg:justify-between">
                <div className="space-y-1">
                  <div className="flex flex-wrap items-center gap-2">
                    <Badge variant="default">{prediction.zone_name}</Badge>
                    {prediction.species && (
                      <Badge variant="secondary">
                        {prediction.species} ({prediction.plant_count})
                      </Badge>
                    )}
                    <Badge variant="secondary">{prediction.growth_stage}</Badge>
                    <Badge variant="water">Source: {prediction.weather_source}</Badge>
                  </div>
                  <p className="text-sm font-medium text-ink">{prediction.summary}</p>
                </div>
                <div className="flex items-center gap-4">
                  <div className="text-right">
                    <div className="text-xs text-inkMuted">5-Day Total Demand</div>
                    <div className="font-mono text-xl font-bold text-ink tabular-nums">
                      {(prediction.total_5day_ml / 1000).toFixed(2)} L
                    </div>
                  </div>
                  {prediction.today_recommended_pump_seconds > 0 && (
                    <Button
                      variant="default"
                      onClick={() => runPrediction(true)}
                      disabled={predictMutation.isPending}
                    >
                      <Droplets className="h-4 w-4" />
                      Irrigate Now ({prediction.today_recommended_pump_seconds}s)
                    </Button>
                  )}
                </div>
              </div>

              {/* 5-day forecast strip */}
              <div className="grid grid-cols-1 gap-3 sm:grid-cols-5">
                {prediction.daily_schedule.map((d) => (
                  <div
                    key={d.date}
                    className="rounded-xl border border-hairline bg-surface p-3.5 space-y-2"
                  >
                    <div className="flex items-center justify-between">
                      <span className="font-mono text-xs font-semibold text-ink">{d.date}</span>
                      <Badge
                        variant={
                          d.action === "IRRIGATE"
                            ? "water"
                            : d.action === "SKIP_RAIN"
                              ? "default"
                              : "secondary"
                        }
                        className="text-[10px]"
                      >
                        {d.action}
                      </Badge>
                    </div>
                    <div className="font-mono text-lg font-bold text-ink tabular-nums">
                      {d.predicted_ml.toFixed(0)} mL
                    </div>
                    <div className="flex items-center justify-between text-xs text-inkMuted font-mono">
                      <span className="flex items-center gap-1">
                        <ThermometerSun className="h-3.5 w-3.5 text-warning" />
                        {d.temp_max_c}°C
                      </span>
                      <span className="flex items-center gap-1">
                        <CloudRain className="h-3.5 w-3.5 text-water" />
                        {d.rain_expected_mm}mm
                      </span>
                    </div>
                  </div>
                ))}
              </div>

              {/* 5-Day Chart */}
              <div className="h-64 w-full">
                <ResponsiveContainer width="100%" height="100%">
                  <ComposedChart data={prediction.daily_schedule}>
                    <CartesianGrid strokeDasharray="3 3" stroke="rgb(var(--gc-hairline))" />
                    <XAxis dataKey="date" tick={{ fontSize: 11 }} />
                    <YAxis yAxisId="left" tick={{ fontSize: 11 }} />
                    <YAxis yAxisId="right" orientation="right" tick={{ fontSize: 11 }} />
                    <Tooltip />
                    <Legend wrapperStyle={{ fontSize: "12px" }} />
                    <Bar
                      yAxisId="left"
                      dataKey="predicted_ml"
                      name="Predicted Water (mL)"
                      fill="#146C4E"
                      radius={[6, 6, 0, 0]}
                    />
                    <Line
                      yAxisId="right"
                      type="monotone"
                      dataKey="rain_expected_mm"
                      name="Forecast Rain (mm)"
                      stroke="#2E6A85"
                      strokeWidth={2}
                    />
                  </ComposedChart>
                </ResponsiveContainer>
              </div>
            </>
          )}
        </CardContent>
      </Card>

      {/* Section 2: ML Model Accuracy & Edge CV Alerts */}
      <div className="grid grid-cols-1 gap-6 lg:grid-cols-12">
        {/* ML Metrics */}
        <Card className="lg:col-span-5">
          <CardHeader>
            <CardTitle>Water Model Accuracy Metrics</CardTitle>
            <CardDescription>{mlMetrics?.model_type || "GradientBoostingRegressor"}</CardDescription>
          </CardHeader>
          <CardContent className="space-y-4">
            <div className="grid grid-cols-3 gap-3">
              <div className="rounded-lg border border-hairline bg-canvas p-3">
                <div className="text-[11px] uppercase tracking-wider text-inkMuted">R² Score</div>
                <div className="mt-1 font-mono text-xl font-bold text-accent tabular-nums">
                  {mlMetrics ? mlMetrics.r2_score.toFixed(3) : "--"}
                </div>
              </div>
              <div className="rounded-lg border border-hairline bg-canvas p-3">
                <div className="text-[11px] uppercase tracking-wider text-inkMuted">MAE</div>
                <div className="mt-1 font-mono text-xl font-bold text-ink tabular-nums">
                  {mlMetrics ? `${mlMetrics.mae_ml.toFixed(0)} mL` : "--"}
                </div>
              </div>
              <div className="rounded-lg border border-hairline bg-canvas p-3">
                <div className="text-[11px] uppercase tracking-wider text-inkMuted">Samples</div>
                <div className="mt-1 font-mono text-xl font-bold text-ink tabular-nums">
                  {mlMetrics?.n_samples ?? "--"}
                </div>
              </div>
            </div>

            <div className="space-y-2.5 pt-1">
              <div className="text-xs font-semibold uppercase tracking-wider text-inkMuted">
                Feature Importances
              </div>
              {mlMetrics &&
                Object.entries(mlMetrics.feature_importances)
                  .sort((a, b) => b[1] - a[1])
                  .map(([feat, imp]) => (
                    <div key={feat} className="space-y-1">
                      <div className="flex justify-between font-mono text-xs">
                        <span className="text-ink">{feat}</span>
                        <span className="text-inkMuted">{(imp * 100).toFixed(1)}%</span>
                      </div>
                      <div className="h-2 w-full overflow-hidden rounded-full bg-surfaceMuted">
                        <div
                          className="h-full rounded-full bg-accent"
                          style={{ width: `${Math.min(100, imp * 100)}%` }}
                        />
                      </div>
                    </div>
                  ))}
            </div>
          </CardContent>
        </Card>

        {/* Active Edge CV Anomalies */}
        <Card className="lg:col-span-7">
          <CardHeader className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
            <div>
              <CardTitle className="flex items-center gap-2">
                <AlertTriangle className="h-5 w-5 text-warning" />
                Live Edge CV Disease Alerts ({activeAlerts.length})
              </CardTitle>
              <CardDescription>
                Real-time leaf detections published by Raspberry Pi YOLO edge nodes.
              </CardDescription>
            </div>
            <PaginationControls
              page={safeAlertsPage}
              totalPages={alertsTotalPages}
              onPageChange={setAlertsPage}
              pageSize={alertsPageSize}
              pageSizeOptions={[4, 8, 15]}
              onPageSizeChange={(size) => {
                setAlertsPageSize(size);
                setAlertsPage(0);
              }}
            />
          </CardHeader>
          <CardContent className="space-y-3">
            {pagedAlerts.map((alert) => (
              <div
                key={alert.id}
                className="flex flex-col gap-3 rounded-xl border border-hairline bg-canvas p-4 sm:flex-row sm:items-center sm:justify-between"
              >
                <div className="space-y-1">
                  <div className="flex flex-wrap items-center gap-2">
                    <span className="font-semibold text-ink">{alert.anomaly_type}</span>
                    <Badge variant={alert.acknowledged ? "default" : "critical"}>
                      {alert.acknowledged ? "Acknowledged" : "Needs Action"}
                    </Badge>
                  </div>
                  <div className="font-mono text-xs text-inkMuted">
                    {alert.zone_id} • {alert.plant_id} • Confidence{" "}
                    {(alert.confidence * 100).toFixed(1)}% • {formatUnixTime(alert.timestamp)}
                  </div>
                </div>
                {!alert.acknowledged ? (
                  <Button size="sm" onClick={() => setAckTarget(alert)}>
                    <CheckCircle2 className="h-4 w-4" />
                    Acknowledge
                  </Button>
                ) : (
                  <Badge variant="secondary">Reviewed</Badge>
                )}
              </div>
            ))}
            {activeAlerts.length === 0 && (
              <div className="py-6 text-center text-sm text-inkMuted">
                No active anomalies detected.
              </div>
            )}
          </CardContent>
        </Card>
      </div>

      {/* Historical Anomaly Logs */}
      <Card>
        <CardHeader className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
          <div>
            <CardTitle>Firestore Anomaly Audit Trail ({anomalyLogs.length})</CardTitle>
            <CardDescription>Historical detections and recorded agronomic interventions</CardDescription>
          </div>
          <PaginationControls
            page={safeLogsPage}
            totalPages={logsTotalPages}
            onPageChange={setLogsPage}
            pageSize={logsPageSize}
            pageSizeOptions={[10, 15, 25, 50]}
            onPageSizeChange={(size) => {
              setLogsPageSize(size);
              setLogsPage(0);
            }}
          />
        </CardHeader>
        <CardContent className="p-0">
          <Table>
            <TableHeader>
              <TableRow>
                <TableHead>Timestamp</TableHead>
                <TableHead>Zone / Plant</TableHead>
                <TableHead>Detected Class</TableHead>
                <TableHead>Confidence</TableHead>
                <TableHead>Action Taken</TableHead>
              </TableRow>
            </TableHeader>
            <TableBody>
              {pagedLogs.map((log) => (
                <TableRow key={log.id}>
                  <TableCell className="font-mono text-xs text-inkMuted tabular-nums">
                    {formatUnixTime(log.timestamp)}
                  </TableCell>
                  <TableCell className="font-mono text-xs">
                    {log.zone_id} / {log.plant_id}
                  </TableCell>
                  <TableCell className="font-medium text-ink">{log.anomaly_type}</TableCell>
                  <TableCell className="font-mono tabular-nums">
                    {(log.confidence * 100).toFixed(1)}%
                  </TableCell>
                  <TableCell>
                    <Badge
                      variant={
                        log.user_action_taken === "PENDING_REVIEW" ? "warning" : "default"
                      }
                    >
                      {log.user_action_taken}
                    </Badge>
                  </TableCell>
                </TableRow>
              ))}
              {anomalyLogs.length === 0 && (
                <TableRow>
                  <TableCell colSpan={5} className="py-8 text-center text-sm text-inkMuted">
                    No anomaly history logs recorded yet.
                  </TableCell>
                </TableRow>
              )}
            </TableBody>
          </Table>
        </CardContent>
      </Card>

      {/* Acknowledge Dialog */}
      <Dialog
        open={Boolean(ackTarget)}
        onClose={() => setAckTarget(null)}
        title="Acknowledge Anomaly Alert"
        description="Log the corrective agronomic action taken for this leaf detection."
      >
        {ackTarget && (
          <div className="space-y-4">
            <div className="rounded-lg border border-hairline bg-canvas p-3 text-xs">
              <div className="font-semibold text-ink">{ackTarget.anomaly_type}</div>
              <div className="font-mono text-inkMuted">
                {ackTarget.zone_id} / {ackTarget.plant_id} ({(ackTarget.confidence * 100).toFixed(1)}%)
              </div>
            </div>
            <div className="space-y-1.5">
              <label className="block text-xs font-semibold uppercase tracking-wider text-inkMuted">
                Action Taken
              </label>
              <Input value={ackAction} onChange={(e) => setAckAction(e.target.value)} />
            </div>
            <div className="flex justify-end gap-2">
              <Button variant="outline" onClick={() => setAckTarget(null)}>
                Cancel
              </Button>
              <Button
                disabled={ackMutation.isPending || !ackTarget.id}
                onClick={() =>
                  ackTarget.id && ackMutation.mutate({ id: ackTarget.id, action: ackAction })
                }
              >
                {ackMutation.isPending ? "Saving..." : "Confirm & Log"}
              </Button>
            </div>
          </div>
        )}
      </Dialog>

      {/* Simulate Edge Alert Dialog */}
      <Dialog
        open={simOpen}
        onClose={() => setSimOpen(false)}
        title="Simulate Raspberry Pi Edge CV Detection"
        description="Injects a detection from the YOLO leaf model class list into RTDB & Firestore."
      >
        <div className="space-y-4">
          <div className="space-y-1.5">
            <label className="block text-xs font-semibold uppercase tracking-wider text-inkMuted">
              Zone
            </label>
            <Select value={zoneId} onChange={(e) => setZoneId(e.target.value)}>
              <option value="zone_1">zone_1 (Tomates)</option>
              <option value="zone_2">zone_2 (Basilic)</option>
              <option value="zone_3">zone_3 (Laitue)</option>
              <option value="zone_4">zone_4 (Fraises)</option>
            </Select>
          </div>
          <div className="space-y-1.5">
            <label className="block text-xs font-semibold uppercase tracking-wider text-inkMuted">
              Disease Class (from class_names.json)
            </label>
            <Select value={simClass} onChange={(e) => setSimClass(e.target.value)}>
              {EDGE_CV_CLASSES.map((c) => (
                <option key={c} value={c}>
                  {c}
                </option>
              ))}
            </Select>
          </div>
          <div className="grid grid-cols-2 gap-3">
            <div className="space-y-1.5">
              <label className="block text-xs font-semibold uppercase tracking-wider text-inkMuted">
                Plant ID
              </label>
              <Input value={simPlant} onChange={(e) => setSimPlant(e.target.value)} />
            </div>
            <div className="space-y-1.5">
              <label className="block text-xs font-semibold uppercase tracking-wider text-inkMuted">
                Confidence (0-1)
              </label>
              <Input
                type="number"
                step="0.01"
                min="0.1"
                max="1"
                value={simConf}
                onChange={(e) => setSimConf(e.target.value)}
              />
            </div>
          </div>
          <div className="flex justify-end gap-2">
            <Button variant="outline" onClick={() => setSimOpen(false)}>
              Cancel
            </Button>
            <Button
              disabled={createAnomalyMutation.isPending}
              onClick={() =>
                createAnomalyMutation.mutate({
                  zone_id: zoneId,
                  plant_id: simPlant,
                  anomaly_type: simClass,
                  confidence: Math.min(1, Math.max(0.1, Number(simConf) || 0.9)),
                })
              }
            >
              {createAnomalyMutation.isPending ? "Publishing..." : "Publish Detection"}
            </Button>
          </div>
        </div>
      </Dialog>
    </div>
  );
};
