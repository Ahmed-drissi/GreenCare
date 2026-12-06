import React from "react";
import { Droplets, Sun, Thermometer, Wind } from "lucide-react";
import type { LiveTelemetryReading } from "@/types/greencare";
import { cn } from "@/lib/utils";

interface ArcGaugeProps {
  label: string;
  value: number;
  unit: string;
  min: number;
  max: number;
  statusText: string;
  toneClass: string;
  strokeColor: string;
  icon: React.ReactNode;
}

const ArcGauge: React.FC<ArcGaugeProps> = ({
  label,
  value,
  unit,
  min,
  max,
  statusText,
  toneClass,
  strokeColor,
  icon,
}) => {
  const pct = Math.max(0, Math.min(1, (value - min) / (max - min)));
  const radius = 44;
  const circumference = Math.PI * radius;
  const dashOffset = circumference * (1 - pct);

  return (
    <div className="flex flex-col justify-between rounded-xl border border-hairline bg-surface p-4">
      <div className="flex items-center justify-between">
        <span className="text-xs font-medium uppercase tracking-wider text-inkMuted">{label}</span>
        <span className="text-inkMuted">{icon}</span>
      </div>

      <div className="relative mx-auto mt-2 flex flex-col items-center">
        <svg width="120" height="68" viewBox="0 0 120 68" className="overflow-visible">
          <path
            d="M 16 60 A 44 44 0 0 1 104 60"
            fill="none"
            stroke="rgb(var(--gc-surface-muted))"
            strokeWidth="9"
            strokeLinecap="round"
          />
          <path
            d="M 16 60 A 44 44 0 0 1 104 60"
            fill="none"
            stroke={strokeColor}
            strokeWidth="9"
            strokeLinecap="round"
            strokeDasharray={circumference}
            strokeDashoffset={dashOffset}
            className="transition-all duration-500 ease-out"
          />
        </svg>
        <div className="-mt-6 text-center">
          <span className="font-mono text-2xl font-bold tabular-nums text-ink">
            {value.toFixed(1)}
          </span>
          <span className="ml-0.5 font-mono text-xs text-inkMuted">{unit}</span>
        </div>
      </div>

      <div className="mt-3 flex items-center justify-between border-t border-hairline pt-2.5 text-xs">
        <span className="font-mono text-inkFaint tabular-nums">
          {min}–{max}
          {unit}
        </span>
        <span className={cn("font-medium", toneClass)}>{statusText}</span>
      </div>
    </div>
  );
};

interface StatusSensorCardProps {
  label: string;
  statusValue: string;
  subtext: string;
  toneClass: string;
  pillBgClass: string;
  icon: React.ReactNode;
}

const StatusSensorCard: React.FC<StatusSensorCardProps> = ({
  label,
  statusValue,
  subtext,
  toneClass,
  pillBgClass,
  icon,
}) => (
  <div className="flex flex-col justify-between rounded-xl border border-hairline bg-surface p-4">
    <div className="flex items-center justify-between">
      <span className="text-xs font-medium uppercase tracking-wider text-inkMuted">{label}</span>
      <span className="text-inkMuted">{icon}</span>
    </div>

    <div className="my-4 flex flex-col items-center justify-center text-center">
      <span
        className={cn(
          "inline-flex items-center rounded-full px-4 py-1.5 font-mono text-xl font-bold tracking-tight",
          pillBgClass,
          toneClass
        )}
      >
        {statusValue}
      </span>
    </div>

    <div className="flex items-center justify-between border-t border-hairline pt-2.5 text-xs">
      <span className="text-inkFaint">Discrete Sensor</span>
      <span className={cn("font-medium", toneClass)}>{subtext}</span>
    </div>
  </div>
);

export const LiveGauges: React.FC<{ reading: LiveTelemetryReading }> = ({ reading }) => {
  const soilRaw = (reading.soil_status || (reading.soil_moisture < 45 ? "Dry" : "Wet")).trim();
  const isDry = soilRaw.toLowerCase().includes("dry");
  const soilLabel = isDry ? "Dry" : "Wet";
  const soilBand = isDry
    ? { subtext: "Needs Water", tone: "text-warning", pillBg: "bg-warningSoft" }
    : { subtext: "Hydrated", tone: "text-water", pillBg: "bg-waterSoft" };

  const temp = reading.temperature ?? 0;
  const tempBand =
    temp >= 30
      ? { text: "High Heat", tone: "text-critical", color: "rgb(var(--gc-critical))" }
      : temp < 19
        ? { text: "Cool", tone: "text-water", color: "rgb(var(--gc-water))" }
        : { text: "Balanced", tone: "text-accent", color: "rgb(var(--gc-accent))" };

  const humidity = reading.air_humidity ?? 0;
  const humBand =
    humidity >= 78
      ? { text: "High RH", tone: "text-warning", color: "rgb(var(--gc-warning))" }
      : humidity < 45
        ? { text: "Dry Air", tone: "text-warning", color: "rgb(var(--gc-warning))" }
        : { text: "Ideal", tone: "text-accent", color: "rgb(var(--gc-accent))" };

  const lightStatus = reading.light_status || (reading.luminosity >= 4000 ? "Bright" : reading.luminosity >= 1000 ? "Dim" : "Dark");
  const lightLower = lightStatus.toLowerCase();
  const lightBand = lightLower.includes("bright")
    ? { subtext: "Full Light", tone: "text-accent", pillBg: "bg-accentSoft" }
    : lightLower.includes("dim")
      ? { subtext: "Moderate", tone: "text-warning", pillBg: "bg-warningSoft" }
      : { subtext: "Low Light", tone: "text-inkMuted", pillBg: "bg-surfaceMuted" };

  return (
    <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-4">
      <StatusSensorCard
        label="Soil Status"
        statusValue={soilLabel}
        subtext={soilBand.subtext}
        toneClass={soilBand.tone}
        pillBgClass={soilBand.pillBg}
        icon={<Droplets className="h-4 w-4" />}
      />
      <ArcGauge
        label="Air Temperature"
        value={temp}
        unit="°C"
        min={10}
        max={45}
        statusText={tempBand.text}
        toneClass={tempBand.tone}
        strokeColor={tempBand.color}
        icon={<Thermometer className="h-4 w-4" />}
      />
      <ArcGauge
        label="Air Humidity"
        value={humidity}
        unit="%"
        min={20}
        max={100}
        statusText={humBand.text}
        toneClass={humBand.tone}
        strokeColor={humBand.color}
        icon={<Wind className="h-4 w-4" />}
      />
      <StatusSensorCard
        label="Light Status"
        statusValue={lightStatus}
        subtext={lightBand.subtext}
        toneClass={lightBand.tone}
        pillBgClass={lightBand.pillBg}
        icon={<Sun className="h-4 w-4" />}
      />
    </div>
  );
};
