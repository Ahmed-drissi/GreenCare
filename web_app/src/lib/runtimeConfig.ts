declare global {
  interface Window {
    __GREENCARE_CONFIG__?: Record<string, string>;
  }
}

export function publicSetting(name: string, developmentValue?: string): string {
  return window.__GREENCARE_CONFIG__?.[name] ?? developmentValue ?? "";
}
