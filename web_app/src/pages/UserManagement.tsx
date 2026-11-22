import React, { useMemo, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Ban, CheckCircle2, Search, Shield, Trash2, UserPlus } from "lucide-react";
import { useAuth } from "@/context/AuthContext";
import {
  createUserApi,
  deleteUserApi,
  fetchUsersApi,
  getApiErrorMessage,
  updateUserApi,
} from "@/services/api";
import type { GreenCareUser } from "@/types/greencare";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Dialog } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Select } from "@/components/ui/select";
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from "@/components/ui/table";
import { formatUnixTime } from "@/lib/utils";

export const UserManagement: React.FC = () => {
  const { user: currentUser } = useAuth();
  const queryClient = useQueryClient();

  const [search, setSearch] = useState("");
  const [roleFilter, setRoleFilter] = useState<"all" | "admin" | "user">("all");
  const [feedback, setFeedback] = useState<{ type: "ok" | "err"; text: string } | null>(null);

  // Add user dialog
  const [addOpen, setAddOpen] = useState(false);
  const [newName, setNewName] = useState("");
  const [newEmail, setNewEmail] = useState("");
  const [newPassword, setNewPassword] = useState("");
  const [newRole, setNewRole] = useState<"user" | "admin">("user");

  // Delete confirmation dialog
  const [userToDelete, setUserToDelete] = useState<GreenCareUser | null>(null);

  const { data: users = [], isLoading, error } = useQuery({
    queryKey: ["admin-users"],
    queryFn: fetchUsersApi,
  });

  const createMutation = useMutation({
    mutationFn: createUserApi,
    onSuccess: (created) => {
      queryClient.invalidateQueries({ queryKey: ["admin-users"] });
      setAddOpen(false);
      setNewName("");
      setNewEmail("");
      setNewPassword("");
      setNewRole("user");
      setFeedback({ type: "ok", text: `Created account for ${created.email} (${created.role}).` });
    },
    onError: (err) => setFeedback({ type: "err", text: getApiErrorMessage(err) }),
  });

  const updateMutation = useMutation({
    mutationFn: ({
      uid,
      payload,
    }: {
      uid: string;
      payload: { role?: "admin" | "user"; status?: "active" | "suspended" };
    }) => updateUserApi(uid, payload),
    onSuccess: (updated) => {
      queryClient.invalidateQueries({ queryKey: ["admin-users"] });
      setFeedback({
        type: "ok",
        text: `Updated ${updated.email}: role=${updated.role}, status=${updated.status}.`,
      });
    },
    onError: (err) => setFeedback({ type: "err", text: getApiErrorMessage(err) }),
  });

  const deleteMutation = useMutation({
    mutationFn: deleteUserApi,
    onSuccess: (_, uid) => {
      queryClient.invalidateQueries({ queryKey: ["admin-users"] });
      setUserToDelete(null);
      setFeedback({ type: "ok", text: `Deleted user account (${uid}).` });
    },
    onError: (err) => setFeedback({ type: "err", text: getApiErrorMessage(err) }),
  });

  const filteredUsers = useMemo(() => {
    const q = search.trim().toLowerCase();
    return users.filter((u) => {
      if (roleFilter !== "all" && u.role !== roleFilter) return false;
      if (!q) return true;
      return (
        u.name.toLowerCase().includes(q) ||
        u.email.toLowerCase().includes(q) ||
        u.uid.toLowerCase().includes(q)
      );
    });
  }, [users, search, roleFilter]);

  const counts = useMemo(
    () => ({
      total: users.length,
      admins: users.filter((u) => u.role === "admin").length,
      active: users.filter((u) => u.status === "active").length,
      suspended: users.filter((u) => u.status === "suspended").length,
    }),
    [users]
  );

  const handleCreateSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (!newName.trim() || !newEmail.includes("@") || newPassword.length < 6) {
      setFeedback({
        type: "err",
        text: "Provide a display name, valid email, and password (min 6 characters).",
      });
      return;
    }
    createMutation.mutate({
      name: newName.trim(),
      email: newEmail.trim(),
      password: newPassword,
      role: newRole,
    });
  };

  return (
    <div className="space-y-6">
      <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
        <div>
          <h1 className="text-2xl font-bold tracking-tight text-ink">User & RBAC Management</h1>
          <p className="text-sm text-inkMuted">
            Provision operator accounts, promote administrators, and suspend compromised access.
          </p>
        </div>
        <Button onClick={() => setAddOpen(true)}>
          <UserPlus className="h-4 w-4" />
          Add User
        </Button>
      </div>

      {/* KPI Strip */}
      <div className="grid grid-cols-2 gap-4 sm:grid-cols-4">
        <div className="rounded-xl border border-hairline bg-surface p-4">
          <div className="text-xs font-semibold uppercase tracking-wider text-inkMuted">Total Users</div>
          <div className="mt-1 font-mono text-2xl font-bold text-ink">{counts.total}</div>
        </div>
        <div className="rounded-xl border border-hairline bg-surface p-4">
          <div className="text-xs font-semibold uppercase tracking-wider text-inkMuted">Admins</div>
          <div className="mt-1 font-mono text-2xl font-bold text-accent">{counts.admins}</div>
        </div>
        <div className="rounded-xl border border-hairline bg-surface p-4">
          <div className="text-xs font-semibold uppercase tracking-wider text-inkMuted">Active</div>
          <div className="mt-1 font-mono text-2xl font-bold text-ink">{counts.active}</div>
        </div>
        <div className="rounded-xl border border-hairline bg-surface p-4">
          <div className="text-xs font-semibold uppercase tracking-wider text-inkMuted">Suspended</div>
          <div className="mt-1 font-mono text-2xl font-bold text-critical">{counts.suspended}</div>
        </div>
      </div>

      {feedback && (
        <div
          className={
            feedback.type === "ok"
              ? "rounded-lg border border-accent/30 bg-accentSoft px-4 py-2.5 text-xs font-medium text-accent"
              : "rounded-lg border border-critical/30 bg-criticalSoft px-4 py-2.5 text-xs font-medium text-critical"
          }
        >
          {feedback.text}
        </div>
      )}

      <Card>
        <CardHeader className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
          <div>
            <CardTitle>Directory ({filteredUsers.length})</CardTitle>
            <CardDescription>Synced with Firebase Auth custom claims & Firestore /users</CardDescription>
          </div>
          <div className="flex flex-col gap-2 sm:flex-row">
            <div className="relative">
              <Search className="pointer-events-none absolute left-3 top-3 h-4 w-4 text-inkFaint" />
              <Input
                placeholder="Search name or email..."
                value={search}
                onChange={(e) => setSearch(e.target.value)}
                className="pl-9 sm:w-60"
              />
            </div>
            <Select
              value={roleFilter}
              onChange={(e) => setRoleFilter(e.target.value as "all" | "admin" | "user")}
              className="sm:w-36"
            >
              <option value="all">All roles</option>
              <option value="admin">Admins</option>
              <option value="user">Operators</option>
            </Select>
          </div>
        </CardHeader>
        <CardContent className="p-0">
          {isLoading ? (
            <div className="p-6 text-sm text-inkMuted">Loading user directory...</div>
          ) : error ? (
            <div className="p-6 text-sm text-critical">{getApiErrorMessage(error)}</div>
          ) : (
            <Table>
              <TableHeader>
                <TableRow>
                  <TableHead>User</TableHead>
                  <TableHead>Role</TableHead>
                  <TableHead>Status</TableHead>
                  <TableHead>Created</TableHead>
                  <TableHead className="text-right">Actions</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {filteredUsers.map((u) => {
                  const isSelf = u.uid === currentUser?.uid;
                  return (
                    <TableRow key={u.uid}>
                      <TableCell>
                        <div className="font-semibold text-ink">
                          {u.name}{" "}
                          {isSelf && (
                            <span className="ml-1 text-[11px] font-medium text-accent">(You)</span>
                          )}
                        </div>
                        <div className="font-mono text-xs text-inkMuted">{u.email}</div>
                      </TableCell>
                      <TableCell>
                        <Badge variant={u.role === "admin" ? "default" : "secondary"}>
                          {u.role}
                        </Badge>
                      </TableCell>
                      <TableCell>
                        <Badge variant={u.status === "active" ? "default" : "critical"}>
                          {u.status}
                        </Badge>
                      </TableCell>
                      <TableCell className="font-mono text-xs text-inkMuted tabular-nums">
                        {u.created_at ? formatUnixTime(u.created_at) : "--"}
                      </TableCell>
                      <TableCell className="text-right">
                        <div className="inline-flex items-center gap-1.5">
                          <Button
                            variant="outline"
                            size="sm"
                            disabled={isSelf || updateMutation.isPending}
                            onClick={() =>
                              updateMutation.mutate({
                                uid: u.uid,
                                payload: { role: u.role === "admin" ? "user" : "admin" },
                              })
                            }
                            title="Toggle role between user and admin"
                          >
                            <Shield className="h-3.5 w-3.5" />
                            {u.role === "admin" ? "Make User" : "Make Admin"}
                          </Button>
                          <Button
                            variant="outline"
                            size="sm"
                            disabled={isSelf || updateMutation.isPending}
                            onClick={() =>
                              updateMutation.mutate({
                                uid: u.uid,
                                payload: {
                                  status: u.status === "active" ? "suspended" : "active",
                                },
                              })
                            }
                          >
                            {u.status === "active" ? (
                              <>
                                <Ban className="h-3.5 w-3.5 text-warning" />
                                Suspend
                              </>
                            ) : (
                              <>
                                <CheckCircle2 className="h-3.5 w-3.5 text-accent" />
                                Activate
                              </>
                            )}
                          </Button>
                          <Button
                            variant="ghost"
                            size="icon"
                            disabled={isSelf || deleteMutation.isPending}
                            onClick={() => setUserToDelete(u)}
                            aria-label={`Delete ${u.email}`}
                            className="text-critical hover:bg-criticalSoft hover:text-critical"
                          >
                            <Trash2 className="h-4 w-4" />
                          </Button>
                        </div>
                      </TableCell>
                    </TableRow>
                  );
                })}
                {filteredUsers.length === 0 && (
                  <TableRow>
                    <TableCell colSpan={5} className="py-8 text-center text-inkMuted">
                      No users match the search filter.
                    </TableCell>
                  </TableRow>
                )}
              </TableBody>
            </Table>
          )}
        </CardContent>
      </Card>

      {/* Add User Dialog */}
      <Dialog
        open={addOpen}
        onClose={() => setAddOpen(false)}
        title="Provision New User"
        description="Creates credentials in Firebase Auth and profile metadata in Firestore."
      >
        <form onSubmit={handleCreateSubmit} className="space-y-4">
          <div className="space-y-1.5">
            <label className="block text-xs font-semibold uppercase tracking-wider text-inkMuted">
              Full Name
            </label>
            <Input
              placeholder="Karim Mansouri"
              value={newName}
              onChange={(e) => setNewName(e.target.value)}
            />
          </div>
          <div className="space-y-1.5">
            <label className="block text-xs font-semibold uppercase tracking-wider text-inkMuted">
              Email Address
            </label>
            <Input
              type="email"
              placeholder="operator@greencare.tn"
              value={newEmail}
              onChange={(e) => setNewEmail(e.target.value)}
            />
          </div>
          <div className="space-y-1.5">
            <label className="block text-xs font-semibold uppercase tracking-wider text-inkMuted">
              Initial Password
            </label>
            <Input
              type="password"
              placeholder="Minimum 6 characters"
              value={newPassword}
              onChange={(e) => setNewPassword(e.target.value)}
            />
          </div>
          <div className="space-y-1.5">
            <label className="block text-xs font-semibold uppercase tracking-wider text-inkMuted">
              Role
            </label>
            <Select
              value={newRole}
              onChange={(e) => setNewRole(e.target.value as "user" | "admin")}
            >
              <option value="user">Operator (user)</option>
              <option value="admin">Administrator (admin)</option>
            </Select>
          </div>
          <div className="flex justify-end gap-2 pt-2">
            <Button type="button" variant="outline" onClick={() => setAddOpen(false)}>
              Cancel
            </Button>
            <Button type="submit" disabled={createMutation.isPending}>
              {createMutation.isPending ? "Creating..." : "Create Account"}
            </Button>
          </div>
        </form>
      </Dialog>

      {/* Delete Confirmation Dialog */}
      <Dialog
        open={Boolean(userToDelete)}
        onClose={() => setUserToDelete(null)}
        title="Delete User Account"
        description="This permanently removes the user from Firebase Auth and Firestore."
      >
        {userToDelete && (
          <div className="space-y-4">
            <p className="text-sm text-ink">
              Are you sure you want to delete{" "}
              <span className="font-semibold">{userToDelete.name}</span> (
              <span className="font-mono text-xs">{userToDelete.email}</span>)?
            </p>
            <div className="flex justify-end gap-2">
              <Button variant="outline" onClick={() => setUserToDelete(null)}>
                Cancel
              </Button>
              <Button
                variant="destructive"
                disabled={deleteMutation.isPending}
                onClick={() => deleteMutation.mutate(userToDelete.uid)}
              >
                {deleteMutation.isPending ? "Deleting..." : "Confirm Delete"}
              </Button>
            </div>
          </div>
        )}
      </Dialog>
    </div>
  );
};
