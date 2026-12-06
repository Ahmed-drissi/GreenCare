import React from "react";
import { BrowserRouter, Navigate, Route, Routes } from "react-router-dom";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { AuthProvider, useAuth } from "@/context/AuthContext";
import { DashboardLayout } from "@/components/DashboardLayout";
import { Login } from "@/pages/Login";
import { Supervision } from "@/pages/Supervision";
import { History } from "@/pages/History";
import { UserManagement } from "@/pages/UserManagement";
import { Predictions } from "@/pages/Predictions";
import { RfidAccessManagement } from "@/pages/RfidAccessManagement";

const queryClient = new QueryClient({
  defaultOptions: {
    queries: {
      retry: 1,
      staleTime: 5000,
    },
  },
});

const AdminRoute: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const { user, loading } = useAuth();
  if (loading) {
    return (
      <div className="flex min-h-screen items-center justify-center bg-canvas text-sm text-inkMuted">
        Verifying administrator session...
      </div>
    );
  }
  if (!user || user.role !== "admin") {
    return <Navigate to="/login" replace />;
  }
  return <DashboardLayout>{children}</DashboardLayout>;
};

export const App: React.FC = () => {
  return (
    <QueryClientProvider client={queryClient}>
      <AuthProvider>
        <BrowserRouter>
          <Routes>
            <Route path="/login" element={<Login />} />
            <Route
              path="/"
              element={
                <AdminRoute>
                  <Supervision />
                </AdminRoute>
              }
            />
            <Route
              path="/history"
              element={
                <AdminRoute>
                  <History />
                </AdminRoute>
              }
            />
            <Route
              path="/users"
              element={
                <AdminRoute>
                  <UserManagement />
                </AdminRoute>
              }
            />
            <Route
              path="/predictions"
              element={
                <AdminRoute>
                  <Predictions />
                </AdminRoute>
              }
            />
            <Route
              path="/rfid"
              element={
                <AdminRoute>
                  <RfidAccessManagement />
                </AdminRoute>
              }
            />
            <Route path="*" element={<Navigate to="/" replace />} />
          </Routes>
        </BrowserRouter>
      </AuthProvider>
    </QueryClientProvider>
  );
};

export default App;
