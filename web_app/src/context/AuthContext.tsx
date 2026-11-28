import React, { createContext, useCallback, useContext, useEffect, useState } from "react";
import { onAuthStateChanged, signInWithEmailAndPassword, signOut } from "firebase/auth";
import { auth, isFirebaseConfigured } from "@/firebase/config";
import {
  DEMO_TOKEN_STORAGE_KEY,
  DEMO_USER_STORAGE_KEY,
  demoLoginApi,
  fetchMeApi,
  getApiErrorMessage,
  setAuthToken,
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
  const [token, setTokenState] = useState<string | null>(null);
  const [loading, setLoading] = useState<boolean>(true);

  const applyToken = useCallback((newToken: string | null) => {
    setTokenState(newToken);
    setAuthToken(newToken);
  }, []);

  useEffect(() => {
    if (isFirebaseConfigured && auth) {
      const unsubscribe = onAuthStateChanged(auth, async (fbUser) => {
        if (!fbUser) {
          setUser(null);
          applyToken(null);
          setLoading(false);
          return;
        }
        try {
          const idTokenResult = await fbUser.getIdTokenResult();
          const role = (idTokenResult.claims.role as "admin" | "user") || "admin";
          const idToken = idTokenResult.token;

          if (role !== "admin") {
            await signOut(auth);
            setUser(null);
            applyToken(null);
          } else {
            setUser({
              uid: fbUser.uid,
              email: fbUser.email || "",
              name: fbUser.displayName || fbUser.email?.split("@")[0] || "Administrator",
              role,
              status: "active",
            });
            applyToken(idToken);
          }
        } catch {
          await signOut(auth).catch(() => {});
          setUser(null);
          applyToken(null);
        } finally {
          setLoading(false);
        }
      });
      return () => unsubscribe();
    }

    // Local Simulator session restoration (when Firebase is NOT configured)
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
          applyToken(null);
        } else {
          setUser(me);
          applyToken(savedToken);
        }
      })
      .catch(() => {
        localStorage.removeItem(DEMO_TOKEN_STORAGE_KEY);
        localStorage.removeItem(DEMO_USER_STORAGE_KEY);
        setUser(null);
        applyToken(null);
      })
      .finally(() => setLoading(false));
  }, [applyToken]);

  const login = useCallback(
    async (email: string, password: string) => {
      if (isFirebaseConfigured && auth) {
        // Authenticate directly with Firebase Auth
        const cred = await signInWithEmailAndPassword(auth, email.trim(), password);
        const tokenResult = await cred.user.getIdTokenResult(true);
        const role = (tokenResult.claims.role as "admin" | "user") || "admin";

        if (role !== "admin") {
          await signOut(auth);
          applyToken(null);
          throw new Error("Administrator privileges required to access the Web Console.");
        }

        const idToken = tokenResult.token;
        applyToken(idToken);
        setUser({
          uid: cred.user.uid,
          email: cred.user.email || email,
          name: cred.user.displayName || email.split("@")[0] || "Administrator",
          role,
          status: "active",
        });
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
        applyToken(res.access_token);
      } catch (err) {
        throw new Error(getApiErrorMessage(err));
      }
    },
    [applyToken]
  );

  const logout = useCallback(async () => {
    if (isFirebaseConfigured && auth) {
      await signOut(auth);
    }
    localStorage.removeItem(DEMO_TOKEN_STORAGE_KEY);
    localStorage.removeItem(DEMO_USER_STORAGE_KEY);
    setUser(null);
    applyToken(null);
  }, [applyToken]);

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
