/** @type {import('tailwindcss').Config} */
export default {
  darkMode: ["class"],
  content: ["./index.html", "./src/**/*.{ts,tsx}"],
  theme: {
    extend: {
      fontFamily: {
        sans: ["Outfit", "system-ui", "sans-serif"],
        mono: ["JetBrains Mono", "ui-monospace", "monospace"],
      },
      colors: {
        canvas: "rgb(var(--gc-canvas) / <alpha-value>)",
        surface: "rgb(var(--gc-surface) / <alpha-value>)",
        surfaceMuted: "rgb(var(--gc-surface-muted) / <alpha-value>)",
        hairline: "rgb(var(--gc-hairline) / <alpha-value>)",
        ink: "rgb(var(--gc-ink) / <alpha-value>)",
        inkMuted: "rgb(var(--gc-ink-muted) / <alpha-value>)",
        inkFaint: "rgb(var(--gc-ink-faint) / <alpha-value>)",
        accent: "rgb(var(--gc-accent) / <alpha-value>)",
        accentSoft: "rgb(var(--gc-accent-soft) / <alpha-value>)",
        onAccent: "rgb(var(--gc-on-accent) / <alpha-value>)",
        warning: "rgb(var(--gc-warning) / <alpha-value>)",
        warningSoft: "rgb(var(--gc-warning-soft) / <alpha-value>)",
        critical: "rgb(var(--gc-critical) / <alpha-value>)",
        criticalSoft: "rgb(var(--gc-critical-soft) / <alpha-value>)",
        water: "rgb(var(--gc-water) / <alpha-value>)",
        waterSoft: "rgb(var(--gc-water-soft) / <alpha-value>)",
      },
    },
  },
  plugins: [],
};
