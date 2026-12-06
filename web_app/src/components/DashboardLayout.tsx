import React, { useEffect, useState } from "react";
import { NavLink, useNavigate } from "react-router-dom";
import {
  Activity,
  BrainCircuit,
  History,
  KeyRound,
  LogOut,
  Menu,
  Moon,
  Sprout,
  Sun,
  Users,
  X,
} from "lucide-react";
import { useAuth } from "@/context/AuthContext";
import { RfidScanAlertBanner } from "@/components/RfidScanAlertBanner";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { cn } from "@/lib/utils";

const NAV_ITEMS = [
  { to: "/", label: "Live Supervision", icon: Activity, end: true },
  { to: "/rfid", label: "RFID & Zones", icon: KeyRound, end: false },
  { to: "/history", label: "History & Export", icon: History, end: false },
  { to: "/users", label: "User Management", icon: Users, end: false },
  { to: "/predictions", label: "ML & Anomalies", icon: BrainCircuit, end: false },
];

export const DashboardLayout: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const { user, authMode, logout } = useAuth();
  const navigate = useNavigate();
  const [mobileOpen, setMobileOpen] = useState(false);
  const [dark, setDark] = useState(() => document.documentElement.classList.contains("dark"));

  useEffect(() => {
    document.documentElement.classList.toggle("dark", dark);
  }, [dark]);

  const handleLogout = async () => {
    await logout();
    navigate("/login", { replace: true });
  };

  const sidebarBody = (
    <div className="flex h-full flex-col justify-between bg-surface p-4">
      <div>
        <div className="flex items-center justify-between border-b border-hairline pb-4">
          <div className="flex items-center gap-2.5">
            <div className="flex h-9 w-9 items-center justify-center rounded-lg bg-accent text-onAccent">
              <Sprout className="h-5 w-5" />
            </div>
            <div>
              <div className="text-base font-bold tracking-tight text-ink">GreenCare</div>
              <div className="text-[11px] font-medium uppercase tracking-wider text-inkMuted">
                Admin Console
              </div>
            </div>
          </div>
          <button
            type="button"
            className="rounded-md p-1 text-inkMuted hover:bg-surfaceMuted lg:hidden"
            onClick={() => setMobileOpen(false)}
            aria-label="Close navigation"
          >
            <X className="h-5 w-5" />
          </button>
        </div>

        <div className="mt-4">
          <Badge variant={authMode === "firebase" ? "default" : "water"} className="w-full justify-center py-1">
            <span className="h-1.5 w-1.5 rounded-full bg-current animate-pulse" />
            {authMode === "firebase" ? "Firebase RTDB Live" : "Simulator Live Mode"}
          </Badge>
        </div>

        <nav className="mt-6 space-y-1">
          {NAV_ITEMS.map((item) => {
            const Icon = item.icon;
            return (
              <NavLink
                key={item.to}
                to={item.to}
                end={item.end}
                onClick={() => setMobileOpen(false)}
                className={({ isActive }) =>
                  cn(
                    "flex items-center gap-3 rounded-lg px-3 py-2.5 text-sm font-medium transition-colors",
                    isActive
                      ? "bg-accentSoft text-accent"
                      : "text-inkMuted hover:bg-surfaceMuted hover:text-ink"
                  )
                }
              >
                <Icon className="h-4 w-4 shrink-0" />
                <span>{item.label}</span>
              </NavLink>
            );
          })}
        </nav>
      </div>

      <div className="space-y-3 border-t border-hairline pt-4">
        <div className="flex items-center justify-between px-1">
          <span className="text-xs font-medium text-inkMuted">Theme</span>
          <Button
            variant="outline"
            size="sm"
            onClick={() => setDark((d) => !d)}
            className="h-8 gap-1.5 px-2.5"
          >
            {dark ? <Sun className="h-3.5 w-3.5" /> : <Moon className="h-3.5 w-3.5" />}
            {dark ? "Light" : "Dark"}
          </Button>
        </div>

        <div className="rounded-lg border border-hairline bg-canvas p-3">
          <div className="truncate text-sm font-semibold text-ink">{user?.name || "Admin"}</div>
          <div className="truncate text-xs text-inkMuted">{user?.email}</div>
          <div className="mt-2 flex items-center justify-between">
            <Badge variant="default" className="uppercase text-[10px]">
              {user?.role || "admin"}
            </Badge>
            <Button
              variant="ghost"
              size="sm"
              onClick={handleLogout}
              className="h-7 gap-1 px-2 text-xs text-critical hover:bg-criticalSoft hover:text-critical"
            >
              <LogOut className="h-3.5 w-3.5" />
              Sign out
            </Button>
          </div>
        </div>
      </div>
    </div>
  );

  return (
    <div className="min-h-screen bg-canvas text-ink lg:flex">
      {/* Desktop persistent sidebar */}
      <aside className="hidden w-64 shrink-0 border-r border-hairline lg:block lg:sticky lg:top-0 lg:h-screen">
        {sidebarBody}
      </aside>

      {/* Mobile drawer */}
      {mobileOpen && (
        <div
          className="fixed inset-0 z-50 flex bg-black/40 lg:hidden"
          onClick={() => setMobileOpen(false)}
        >
          <aside className="h-full w-64 border-r border-hairline" onClick={(e) => e.stopPropagation()}>
            {sidebarBody}
          </aside>
        </div>
      )}

      <div className="flex min-w-0 flex-1 flex-col">
        <header className="sticky top-0 z-30 flex items-center justify-between border-b border-hairline bg-surface/90 px-4 py-3 backdrop-blur lg:hidden">
          <div className="flex items-center gap-2">
            <Sprout className="h-5 w-5 text-accent" />
            <span className="font-bold tracking-tight">GreenCare Admin</span>
          </div>
          <Button
            variant="outline"
            size="icon"
            onClick={() => setMobileOpen(true)}
            aria-label="Open navigation"
          >
            <Menu className="h-5 w-5" />
          </Button>
        </header>

        <main className="mx-auto w-full max-w-7xl flex-1 p-4 sm:p-6 lg:p-8">
          <RfidScanAlertBanner />
          {children}
        </main>
      </div>
    </div>
  );
};
