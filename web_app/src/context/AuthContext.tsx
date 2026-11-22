import React, { createContext, useCallback, useContext, useEffect, useState } from "react";
import { onAuthStateChanged, signInWithEmailAndPassword, signOut } from "firebase/auth";
import { doc, getDoc } from "firebase/firestore";
import { auth, firestore, isFirebaseConfigured } from "@/firebase/config";
import {
  DEMO_TOKEN_STORAGE_KEY,
  DEMO_USER_STORAGE_KEY,
  demoLoginApi,
  fetchMeApi,
  getApiErrorMessage,
} from "@/services/api";
import type { GreenCareUser } from "@/types/greencare";

interface AuthContextValue {
  user: GreenCareUser | null;
  token: string | null;
  loading: boolean;
  authMode: "firebase" | "local_simulator";
  login: (email: string, password: string) => Promise<void>;
  logout: () => Promise<void>;
}

const AuthContext = createContext<AuthContextValue | null>(null);

export const AuthProvider: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const [user, setUser] = useState<GreenCareUser | null>(null);
  const [token, setToken] = useState<string | null>(null);
  const [loading, setLoading] = useState<boolean>(true);

  useEffect(() => {
    if (isFirebaseConfigured && auth && firestore) {
      const unsubscribe = onAuthStateChanged(auth, async (fbUser) => {
        if (!fbUser) {
          setUser(null);
          setToken(null);
          setLoading(false);
          return;
        }
        try {
          const idTokenResult = await fbUser.getIdTokenResult();
          const userSnap = await getDoc(doc(firestore!, "users", fbUser.uid));
          const fsData = userSnap.exists() ? userSnap.data() : {};
          const role = (fsData?.role || idTokenResult.claims.role || "user") as "admin" | "user";
          const status = (fsData?.status || "active") as "active" | "suspended";
          if (role !== "admin" || status === "suspended") {
            await signOut(auth!);
            setUser(null);
            setToken(null);
          } else {
            setUser({
              uid: fbUser.uid,
              email: fbUser.email || "",
              name: fsData?.name || fbUser.displayName || "Admin",
              role,
              status,
            });
            setToken(idTokenResult.token);
          }
        } catch {
          setUser(null);
          setToken(null);
        } finally {
          setLoading(false);
        }
      });
      return () => unsubscribe();
    }

    // Local Simulator session restoration
    const savedToken = localStorage.getItem(DEMO_TOKEN_STORAGE_KEY);
    if (!savedToken) {
      setLoading(false);
      return;
    }

    fetchMeApi()
      .then((me) => {
        if (me.role !== "admin" || me.status === "suspended") {
          localStorage.removeItem(DEMO_TOKEN_STORAGE_KEY);
          localStorage.removeItem(DEMO_USER_STORAGE_KEY);
          setUser(null);
          setToken(null);
        } else {
          setUser(me);
          setToken(savedToken);
        }
      })
      .catch(() => {
        localStorage.removeItem(DEMO_TOKEN_STORAGE_KEY);
        localStorage.removeItem(DEMO_USER_STORAGE_KEY);
        setUser(null);
        setToken(null);
      })
      .finally(() => setLoading(false));
  }, []);

  const login = useCallback(async (email: string, password: string) => {
    if (isFirebaseConfigured && auth && firestore) {
      const cred = await signInWithEmailAndPassword(auth, email.trim(), password);
      const tokenRes = await cred.user.getIdTokenResult(true);
      const snap = await getDoc(doc(firestore, "users", cred.user.uid));
      const fsData = snap.exists() ? snap.data() : {};
      const role = (fsData?.role || tokenRes.claims.role || "user") as "admin" | "user";
      const status = (fsData?.status || "active") as "active" | "suspended";
      if (status === "suspended") {
        await signOut(auth);
        throw new Error("Account is suspended. Contact a system administrator.");
      }
      if (role !== "admin") {
        await signOut(auth);
        throw new Error("Administrator privileges required to access the Web Console.");
      }
      setUser({
        uid: cred.user.uid,
        email: cred.user.email || email,
        name: fsData?.name || cred.user.displayName || "Administrator",
        role,
        status,
      });
      setToken(tokenRes.token);
      return;
    }

    try {
      const res = await demoLoginApi(email, password);
      if (res.user.role !== "admin") {
        throw new Error("Administrator privileges required to access the Web Console.");
      }
      localStorage.setItem(DEMO_TOKEN_STORAGE_KEY, res.access_token);
      localStorage.setItem(DEMO_USER_STORAGE_KEY, JSON.stringify(res.user));
      setUser(res.user);
      setToken(res.access_token);
    } catch (err) {
      throw new Error(getApiErrorMessage(err));
    }
  }, []);

  const logout = useCallback(async () => {
    if (isFirebaseConfigured && auth) {
      await signOut(auth);
    }
    localStorage.removeItem(DEMO_TOKEN_STORAGE_KEY);
    localStorage.removeItem(DEMO_USER_STORAGE_KEY);
    setUser(null);
    setToken(null);
  }, []);

  return (
    <AuthContext.Provider
      value={{
        user,
        token,
        loading,
        authMode: isFirebaseConfigured ? "firebase" : "local_simulator",
        login,
        logout,
      }}
    >
      {children}
    </AuthContext.Provider>
  );
};

export function useAuth() {
  const ctx = useContext(AuthContext);
  if (!ctx) throw new Error("useAuth must be used inside AuthProvider");
  return ctx;
}
