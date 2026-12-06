import React from "react";
import {
  CartesianGrid,
  ComposedChart,
  Legend,
  Line,
  ResponsiveContainer,
  Tooltip,
  XAxis,
  YAxis,
} from "recharts";
import type { TelemetryHistoryRecord } from "@/types/greencare";
import { formatShortTime } from "@/lib/utils";

export type SensorKey =
  | "soil_moisture"
  | "temperature"
  | "air_humidity"
  | "water_tank_level"
  | "luminosity"
  | "co_level";

export const SENSOR_SERIES: Record<
  SensorKey,
  { label: string; unit: string; color: string; axis: "left" | "right" }
> = {
  soil_moisture: { label: "Soil Moisture", unit: "%", color: "#146C4E", axis: "left" },
  temperature: { label: "Temperature", unit: "°C", color: "#B3261E", axis: "left" },
  air_humidity: { label: "Air Humidity", unit: "%", color: "#2E6A85", axis: "left" },
  water_tank_level: { label: "Water Tank", unit: "%", color: "#4E8EA8", axis: "left" },
  luminosity: { label: "Luminosity", unit: "Lux", color: "#A9661B", axis: "right" },
  co_level: { label: "CO Level", unit: "ppm", color: "#6A756E", axis: "right" },
};

interface TelemetryChartProps {
  data: TelemetryHistoryRecord[];
  activeSensors: SensorKey[];
}

export const TelemetryChart: React.FC<TelemetryChartProps> = ({ data, activeSensors }) => {
  const hasRightAxis = activeSensors.some((k) => SENSOR_SERIES[k].axis === "right");
  const chartData = data.map((row) => ({
    ...row,
    label: formatShortTime(row.timestamp),
  }));

  if (chartData.length === 0) {
    return (
      <div className="flex h-80 items-center justify-center rounded-lg border border-dashed border-hairline text-sm text-inkMuted">
        No telemetry history records match the selected filters.
      </div>
    );
  }

  return (
    <div className="h-[360px] w-full">
      <ResponsiveContainer width="100%" height="100%">
        <ComposedChart data={chartData} margin={{ top: 10, right: 16, left: 0, bottom: 4 }}>
          <CartesianGrid strokeDasharray="3 3" stroke="rgb(var(--gc-hairline))" />
          <XAxis
            dataKey="label"
            tick={{ fontSize: 11, fill: "rgb(var(--gc-ink-muted))" }}
            minTickGap={28}
          />
          <YAxis
            yAxisId="left"
            tick={{ fontSize: 11, fill: "rgb(var(--gc-ink-muted))" }}
            width={42}
          />
          {hasRightAxis && (
            <YAxis
              yAxisId="right"
              orientation="right"
              tick={{ fontSize: 11, fill: "rgb(var(--gc-ink-muted))" }}
              width={56}
            />
          )}
          <Tooltip
            contentStyle={{
              backgroundColor: "rgb(var(--gc-surface))",
              borderColor: "rgb(var(--gc-hairline))",
              borderRadius: "10px",
              fontSize: "12px",
              fontFamily: "JetBrains Mono, monospace",
            }}
            labelFormatter={(_, payload) => {
              const ts = payload?.[0]?.payload?.timestamp;
              return ts ? new Date(ts * 1000).toLocaleString() : "";
            }}
          />
          <Legend wrapperStyle={{ fontSize: "12px" }} />
          {activeSensors.map((key) => {
            const cfg = SENSOR_SERIES[key];
            return (
              <Line
                key={key}
                yAxisId={cfg.axis}
                type="monotone"
                dataKey={key}
                name={`${cfg.label} (${cfg.unit})`}
                stroke={cfg.color}
                strokeWidth={2}
                dot={false}
                activeDot={{ r: 4 }}
              />
            );
          })}
        </ComposedChart>
      </ResponsiveContainer>
    </div>
  );
};
