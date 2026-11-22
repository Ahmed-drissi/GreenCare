import React, { useState } from "react";
import { Navigate, useNavigate } from "react-router-dom";
import { Eye, EyeOff, Lock, Mail, ShieldCheck, Sprout } from "lucide-react";
import { useAuth } from "@/context/AuthContext";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent } from "@/components/ui/card";
import { Input } from "@/components/ui/input";

export const Login: React.FC = () => {
  const { user, authMode, login } = useAuth();
  const navigate = useNavigate();

  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [showPassword, setShowPassword] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [submitting, setSubmitting] = useState(false);

  if (user) {
    return <Navigate to="/" replace />;
  }

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    if (!email.trim() || !email.includes("@")) {
      setError("Please enter a valid administrator email address.");
      return;
    }
    if (password.length < 6) {
      setError("Password must be at least 6 characters.");
      return;
    }

    setSubmitting(true);
    try {
      await login(email, password);
      navigate("/", { replace: true });
    } catch (err) {
      setError(err instanceof Error ? err.message : "Authentication failed");
    } finally {
      setSubmitting(false);
    }
  };

  const fillDemoAdmin = () => {
    setEmail("admin@greencare.tn");
    setPassword("GreenCare2026!");
    setError(null);
  };

  return (
    <div className="flex min-h-screen bg-canvas">
      {/* Left architectural botanical panel */}
      <div className="hidden w-[44%] flex-col justify-between border-r border-hairline bg-surface p-10 lg:flex">
        <div>
          <div className="flex items-center gap-3">
            <div className="flex h-11 w-11 items-center justify-center rounded-xl bg-accent text-onAccent">
              <Sprout className="h-6 w-6" />
            </div>
            <div>
              <h1 className="text-xl font-bold tracking-tight text-ink">GreenCare</h1>
              <p className="text-xs font-medium uppercase tracking-widest text-inkMuted">
                Smart Greenhouse Platform
              </p>
            </div>
          </div>

          <div className="mt-16 max-w-md space-y-4">
            <Badge variant="default">Administrative Supervision</Badge>
            <h2 className="text-3xl font-bold tracking-tight text-ink">
              Precision microclimate control & agronomic intelligence.
            </h2>
            <p className="text-sm leading-relaxed text-inkMuted">
              Monitor live RTDB zone telemetry, inspect 15-minute Firestore sensor histories,
              validate edge computer-vision leaf diagnostics, and govern operator access.
            </p>
          </div>
        </div>

        <div className="grid grid-cols-3 gap-4 border-t border-hairline pt-6">
          <div>
            <div className="font-mono text-lg font-bold text-ink">4 Zones</div>
            <div className="text-xs text-inkMuted">RTDB Live Bus</div>
          </div>
          <div>
            <div className="font-mono text-lg font-bold text-ink">FAO-56 ML</div>
            <div className="text-xs text-inkMuted">5-Day Water Model</div>
          </div>
          <div>
            <div className="font-mono text-lg font-bold text-ink">27 Classes</div>
            <div className="text-xs text-inkMuted">Edge CV Alerts</div>
          </div>
        </div>
      </div>

      {/* Right login form */}
      <div className="flex flex-1 items-center justify-center p-6">
        <div className="w-full max-w-md space-y-6">
          <div className="flex items-center justify-between">
            <div className="flex items-center gap-2 lg:hidden">
              <Sprout className="h-6 w-6 text-accent" />
              <span className="text-lg font-bold">GreenCare Admin</span>
            </div>
            <Badge variant={authMode === "firebase" ? "default" : "water"}>
              <ShieldCheck className="h-3.5 w-3.5" />
              {authMode === "firebase" ? "Firebase Auth" : "Local Simulator Mode"}
            </Badge>
          </div>

          <Card>
            <CardContent className="p-6 pt-6">
              <div className="mb-6">
                <h2 className="text-2xl font-bold tracking-tight text-ink">Administrator Sign In</h2>
                <p className="mt-1 text-sm text-inkMuted">
                  Access requires an active account with <code className="font-mono text-xs">admin</code> role.
                </p>
              </div>

              <form onSubmit={handleSubmit} className="space-y-4">
                <div className="space-y-1.5">
                  <label htmlFor="email" className="block text-xs font-semibold uppercase tracking-wider text-inkMuted">
                    Email Address
                  </label>
                  <div className="relative">
                    <Mail className="pointer-events-none absolute left-3 top-3 h-4 w-4 text-inkFaint" />
                    <Input
                      id="email"
                      type="email"
                      autoComplete="email"
                      placeholder="admin@greencare.tn"
                      value={email}
                      onChange={(e) => setEmail(e.target.value)}
                      className="pl-9"
                    />
                  </div>
                </div>

                <div className="space-y-1.5">
                  <label htmlFor="password" className="block text-xs font-semibold uppercase tracking-wider text-inkMuted">
                    Password
                  </label>
                  <div className="relative">
                    <Lock className="pointer-events-none absolute left-3 top-3 h-4 w-4 text-inkFaint" />
                    <Input
                      id="password"
                      type={showPassword ? "text" : "password"}
                      autoComplete="current-password"
                      placeholder="••••••••••••"
                      value={password}
                      onChange={(e) => setPassword(e.target.value)}
                      className="pl-9 pr-10"
                    />
                    <button
                      type="button"
                      onClick={() => setShowPassword((v) => !v)}
                      className="absolute right-2.5 top-2.5 rounded p-0.5 text-inkFaint hover:text-ink"
                      aria-label={showPassword ? "Hide password" : "Show password"}
                    >
                      {showPassword ? <EyeOff className="h-4 w-4" /> : <Eye className="h-4 w-4" />}
                    </button>
                  </div>
                </div>

                {error && (
                  <div
                    role="alert"
                    className="rounded-lg border border-critical/30 bg-criticalSoft px-3 py-2 text-xs font-medium text-critical"
                  >
                    {error}
                  </div>
                )}

                <Button type="submit" className="w-full" size="lg" disabled={submitting}>
                  {submitting ? "Verifying credentials..." : "Sign in to Console"}
                </Button>
              </form>

              {authMode === "local_simulator" && (
                <div className="mt-5 rounded-lg border border-hairline bg-canvas p-3.5 text-xs">
                  <div className="flex items-center justify-between gap-2">
                    <div>
                      <div className="font-semibold text-ink">Demo Admin Credentials</div>
                      <div className="mt-0.5 font-mono text-inkMuted">
                        admin@greencare.tn / GreenCare2026!
                      </div>
                    </div>
                    <Button type="button" variant="outline" size="sm" onClick={fillDemoAdmin}>
                      Auto-fill
                    </Button>
                  </div>
                </div>
              )}
            </CardContent>
          </Card>
        </div>
      </div>
    </div>
  );
};
