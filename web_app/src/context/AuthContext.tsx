import React, { createContext, useCallback, useContext, useEffect, useRef, useState } from "react";
import axios from "axios";
import { useQueryClient } from "@tanstack/react-query";
import { onIdTokenChanged, signInWithEmailAndPassword, signOut } from "firebase/auth";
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
  const queryClient = useQueryClient();
  const [user, setUser] = useState<GreenCareUser | null>(null);
  const [token, setTokenState] = useState<string | null>(null);
  const [loading, setLoading] = useState<boolean>(true);
  const lastUidRef = useRef<string | null>(null);

  const applyToken = useCallback((newToken: string | null) => {
    setTokenState(newToken);
    setAuthToken(newToken);
  }, []);

  const clearCachedSessionData = useCallback(() => {
    queryClient.clear();
    try {
      localStorage.removeItem("gc_active_conversation_id");
    } catch {
      // ignore storage errors
    }
  }, [queryClient]);

  useEffect(() => {
    if (isFirebaseConfigured && auth) {
      const fbAuth = auth;
      const unsubscribe = onIdTokenChanged(fbAuth, async (fbUser) => {
        if (!fbUser) {
          if (lastUidRef.current !== null) {
            clearCachedSessionData();
          }
          lastUidRef.current = null;
          setUser(null);
          applyToken(null);
          setLoading(false);
          return;
        }
        if (lastUidRef.current && lastUidRef.current !== fbUser.uid) {
          clearCachedSessionData();
        }
        lastUidRef.current = fbUser.uid;
        try {
          const idTokenResult = await fbUser.getIdTokenResult();
          const idToken = idTokenResult.token;
          applyToken(idToken);

          try {
            const me = await fetchMeApi();
            if (me.role !== "admin" || me.status === "suspended") {
              await signOut(fbAuth);
              setUser(null);
              applyToken(null);
            } else {
              setUser(me);
            }
          } catch (err) {
            if (axios.isAxiosError(err) && (err.response?.status === 401 || err.response?.status === 403)) {
              await signOut(fbAuth).catch(() => {});
              setUser(null);
              applyToken(null);
            } else {
              const claimRole = idTokenResult.claims.role as "admin" | "user" | undefined;
              if (claimRole && claimRole !== "admin") {
                await signOut(fbAuth).catch(() => {});
                setUser(null);
                applyToken(null);
              } else {
                setUser({
                  uid: fbUser.uid,
                  email: fbUser.email || "",
                  name: fbUser.displayName || fbUser.email?.split("@")[0] || "Administrator",
                  role: claimRole || "admin",
                  status: "active",
                });
              }
            }
          }
        } catch {
          await signOut(fbAuth).catch(() => {});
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
          clearCachedSessionData();
          setUser(null);
          applyToken(null);
        } else {
          lastUidRef.current = me.uid;
          setUser(me);
          applyToken(savedToken);
        }
      })
      .catch(() => {
        localStorage.removeItem(DEMO_TOKEN_STORAGE_KEY);
        localStorage.removeItem(DEMO_USER_STORAGE_KEY);
        clearCachedSessionData();
        setUser(null);
        applyToken(null);
      })
      .finally(() => setLoading(false));
  }, [applyToken, clearCachedSessionData]);

  const login = useCallback(
    async (email: string, password: string) => {
      if (isFirebaseConfigured && auth) {
        // Authenticate with Firebase Auth and verify the token against the backend
        const cred = await signInWithEmailAndPassword(auth, email.trim(), password);
        const tokenResult = await cred.user.getIdTokenResult(true);
        const idToken = tokenResult.token;
        applyToken(idToken);

        try {
          const me = await fetchMeApi();
          if (me.role !== "admin") {
            await signOut(auth);
            applyToken(null);
            setUser(null);
            throw new Error("Administrator privileges required to access the Web Console.");
          }
          if (me.status === "suspended") {
            await signOut(auth);
            applyToken(null);
            setUser(null);
            throw new Error("Account is suspended.");
          }
          setUser(me);
          return;
        } catch (err) {
          await signOut(auth).catch(() => {});
          applyToken(null);
          setUser(null);
          throw new Error(getApiErrorMessage(err));
        }
      }

      try {
        const res = await demoLoginApi(email, password);
        if (res.user.role !== "admin") {
          throw new Error("Administrator privileges required to access the Web Console.");
        }
        clearCachedSessionData();
        lastUidRef.current = res.user.uid;
        localStorage.setItem(DEMO_TOKEN_STORAGE_KEY, res.access_token);
        localStorage.setItem(DEMO_USER_STORAGE_KEY, JSON.stringify(res.user));
        setUser(res.user);
        applyToken(res.access_token);
      } catch (err) {
        throw new Error(getApiErrorMessage(err));
      }
    },
    [applyToken, clearCachedSessionData]
  );

  const logout = useCallback(async () => {
    if (isFirebaseConfigured && auth) {
      await signOut(auth);
    }
    localStorage.removeItem(DEMO_TOKEN_STORAGE_KEY);
    localStorage.removeItem(DEMO_USER_STORAGE_KEY);
    lastUidRef.current = null;
    clearCachedSessionData();
    setUser(null);
    applyToken(null);
  }, [applyToken, clearCachedSessionData]);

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
