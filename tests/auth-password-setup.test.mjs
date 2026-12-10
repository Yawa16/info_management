import assert from "node:assert/strict";
import fs from "node:fs";
import test from "node:test";
import vm from "node:vm";
import ts from "typescript";

const setupRedirect =
  "https://hope.example/auth/callback?flow=recovery&next=/reset-password/update";

function loadAction(relativePath, dependencies) {
  const source = fs.readFileSync(new URL(relativePath, import.meta.url), "utf8");
  const js = ts.transpileModule(source, {
    compilerOptions: { module: ts.ModuleKind.CommonJS },
  }).outputText;
  const exports = {};

  vm.runInNewContext(js, {
    exports,
    URL,
    require: (name) => {
      if (name === "node:crypto") {
        return { randomBytes: () => Buffer.alloc(32) };
      }
      if (name in dependencies) return dependencies[name];
      if (name === "next/headers") {
        return { headers: async () => ({ get: () => "https://hope.example" }) };
      }
      throw new Error(`Unexpected dependency: ${name}`);
    },
    console: { error() {} },
  });

  return exports;
}

function loginHarness(mustChangePassword, role = "user") {
  const calls = [];
  const supabase = {
    auth: {
      signInWithPassword: async () => ({
        data: { user: { id: "user-id" } },
        error: null,
      }),
      signOut: async () => {
        calls.push("signOut");
        return { error: null };
      },
    },
  };
  const actions = loadAction("../lib/actions/auth.ts", {
    "next/navigation": {
      redirect: (path) => {
        throw new Error(`redirect:${path}`);
      },
    },
    "@/lib/auth/access": {
      getProfileAccess: async () => ({
        status: "approved",
        role,
        mustChangePassword,
      }),
      requiresPasswordSetup: (access) =>
        access.status === "approved" &&
        access.role !== "superadmin" &&
        access.mustChangePassword,
    },
    "@/lib/supabase/admin": {
      createSupabaseAdminClient: () => ({}),
    },
    "@/lib/supabase/server": {
      createSupabaseServerClient: async () => supabase,
    },
    "@/lib/site-url": {
      getPasswordRecoveryRedirectUrl: () => setupRedirect,
      getSiteUrl: () => "https://hope.example",
    },
  });

  return { loginUser: actions.loginUser, calls };
}

function loginForm() {
  const form = new FormData();
  form.set("email", "user@example.com");
  form.set("password", "temporary-password");
  return form;
}

test("first login does not redirect to a password form; it signs out and directs the user to email", async () => {
  const harness = loginHarness(true);
  const result = await harness.loginUser({ status: "idle", message: "" }, loginForm());

  assert.equal(result.status, "error");
  assert.match(result.message, /password setup link from your email/i);
  assert.match(result.message, /Forgot password to request it/i);
  assert.deepEqual(harness.calls, ["signOut"]);
});

test("approved users who have completed setup still go to the dashboard", async () => {
  const harness = loginHarness(false);
  await assert.rejects(
    harness.loginUser({ status: "idle", message: "" }, loginForm()),
    /redirect:\/dashboard/,
  );
  assert.deepEqual(harness.calls, []);
});

test("superadmins with a legacy setup flag can sign in with their existing password", async () => {
  const harness = loginHarness(true, "superadmin");
  await assert.rejects(
    harness.loginUser({ status: "idle", message: "" }, loginForm()),
    /redirect:\/dashboard/,
  );
  assert.deepEqual(harness.calls, []);
});

test("registration generates a private password and creates a pending setup profile", async () => {
  const calls = [];
  const supabase = {
    auth: {
      signUp: async (input) => {
        calls.push({ type: "signUp", input });
        return {
          data: { user: { id: "new-user-id", identities: [{}] }, session: null },
          error: null,
        };
      },
    },
  };
  const adminClient = {
    from: (table) => ({
      insert: async (values) => {
        calls.push({ type: "profile", table, values });
        return { error: null };
      },
    }),
  };
  const actions = loadAction("../lib/actions/auth.ts", {
    "next/navigation": {
      redirect: (path) => {
        throw new Error(`redirect:${path}`);
      },
    },
    "@/lib/auth/access": {
      getProfileAccess: async () => ({ status: "unavailable" }),
      requiresPasswordSetup: () => false,
    },
    "@/lib/supabase/admin": {
      createSupabaseAdminClient: () => adminClient,
    },
    "@/lib/supabase/server": {
      createSupabaseServerClient: async () => supabase,
    },
    "@/lib/site-url": {
      getPasswordRecoveryRedirectUrl: () => setupRedirect,
      getSiteUrl: () => "https://hope.example",
    },
  });
  const form = new FormData();
  form.set("firstName", "Sam");
  form.set("lastName", "User");
  form.set("email", "sam@example.com");
  form.set("password", "browser-supplied-password");

  const result = await actions.registerUser({ status: "idle", message: "" }, form);
  const signUp = calls.find((call) => call.type === "signUp").input;
  const profile = calls.find((call) => call.type === "profile");

  assert.equal(result.status, "success");
  assert.notEqual(signUp.password, "browser-supplied-password");
  assert.equal(signUp.options.emailRedirectTo, "https://hope.example/auth/callback?flow=email-registration");
  assert.deepEqual(JSON.parse(JSON.stringify(profile.values)), {
    id: "new-user-id",
    first_name: "Sam",
    last_name: "User",
    email: "sam@example.com",
    role: "user",
    approval_status: "pending",
    must_change_password: true,
  });
});

test("the password setup gate only exempts Superadmins", () => {
  const access = loadAction("../lib/auth/access.ts", {
    "server-only": {},
    "next/headers": { cookies: async () => ({ getAll: () => [] }) },
    "next/navigation": { redirect() {} },
    "@/lib/supabase/admin": { createSupabaseAdminClient() {} },
    "@/lib/supabase/server": { createSupabaseServerClient: async () => ({}) },
  });

  assert.equal(access.requiresPasswordSetup({
    status: "approved",
    role: "user",
    mustChangePassword: true,
  }), true);
  assert.equal(access.requiresPasswordSetup({
    status: "approved",
    role: "superadmin",
    mustChangePassword: true,
  }), false);
  assert.equal(access.requiresPasswordSetup({
    status: "approved",
    role: "admin",
    mustChangePassword: true,
  }), true);
});

test("password setup from the approval email clears the first-login flag", async () => {
  const calls = [];
  const userId = "22222222-2222-4222-8222-222222222222";
  const supabase = {
    auth: {
      getUser: async () => ({
        data: { user: { id: userId } },
        error: null,
      }),
      updateUser: async ({ password }) => {
        calls.push({ type: "password", password });
        return { error: null };
      },
      signOut: async () => {
        calls.push({ type: "signOut" });
        return { error: null };
      },
    },
  };
  const adminClient = {
    from: (table) => ({
      update: (values) => {
        calls.push({ type: "profileUpdate", table, values });
        const query = {
          eq: () => query,
          in: () => query,
          select: async () => ({
            data: [{ id: userId }],
            error: null,
          }),
        };
        return query;
      },
    }),
  };
  const actions = loadAction("../lib/actions/auth.ts", {
    "next/navigation": {
      redirect: (path) => {
        throw new Error(`redirect:${path}`);
      },
    },
    "@/lib/auth/access": {
      getProfileAccess: async () => ({
        status: "approved",
        role: "user",
        mustChangePassword: true,
      }),
      requiresPasswordSetup: (access) =>
        access.status === "approved" &&
        access.role !== "superadmin" &&
        access.mustChangePassword,
    },
    "@/lib/supabase/admin": {
      createSupabaseAdminClient: () => adminClient,
    },
    "@/lib/supabase/server": {
      createSupabaseServerClient: async () => supabase,
    },
    "@/lib/site-url": {
      getPasswordRecoveryRedirectUrl: () => setupRedirect,
      getSiteUrl: () => "https://hope.example",
    },
  });
  const form = new FormData();
  form.set("password", "new-secure-password");
  form.set("confirmPassword", "new-secure-password");

  await assert.rejects(
    actions.updatePassword({ status: "idle", message: "" }, form),
    /redirect:\/login\?notice=password-updated/,
  );
  assert.ok(calls.some((call) =>
    call.type === "profileUpdate" &&
    call.table === "profiles" &&
    call.values.must_change_password === false));
  assert.ok(calls.some((call) => call.type === "signOut"));
});

function approvalHarness(emailError = null) {
  const calls = [];
  const actorId = "11111111-1111-4111-8111-111111111111";
  const targetId = "22222222-2222-4222-8222-222222222222";
  const supabase = {
    auth: {
      getUser: async () => ({
        data: { user: { id: actorId } },
        error: null,
      }),
      resetPasswordForEmail: async (email, options) => {
        calls.push({ type: "email", email, options });
        return { error: emailError };
      },
    },
  };
  const adminClient = {
    from: (table) => ({
      select: () => ({
        eq: () => ({
          maybeSingle: async () => ({
            data: {
              role: "superadmin",
              approval_status: "active",
              is_blocked: false,
            },
            error: null,
          }),
        }),
      }),
      update: (values) => {
        calls.push({ type: "update", table, values });
        const query = {
          eq: () => query,
          select: async () => ({
            data: [{ id: targetId, email: "approved@example.com" }],
            error: null,
          }),
        };
        return query;
      },
    }),
  };
  const actions = loadAction("../lib/actions/users.ts", {
    "next/cache": { revalidatePath: (path) => calls.push({ type: "revalidate", path }) },
    "@/lib/supabase/admin": {
      createSupabaseAdminClient: () => adminClient,
    },
    "@/lib/supabase/server": {
      createSupabaseServerClient: async () => supabase,
    },
    "@/lib/site-url": {
      getPasswordRecoveryRedirectUrl: () => setupRedirect,
    },
  });
  const form = new FormData();
  form.set("userId", targetId);

  return {
    approvePendingUser: actions.approvePendingUser,
    calls,
    form,
  };
}

test("approving a user sends a secure password setup link", async () => {
  const harness = approvalHarness();
  const result = await harness.approvePendingUser(
    { status: "idle", message: "" },
    harness.form,
  );

  assert.equal(result.status, "success");
  assert.match(result.message, /secure password setup link was sent/i);
  const emailCall = harness.calls.find((call) => call.type === "email");
  assert.equal(emailCall.email, "approved@example.com");
  assert.deepEqual({ ...emailCall.options }, { redirectTo: setupRedirect });
});

test("approval remains explicit when password setup email delivery fails", async () => {
  const harness = approvalHarness({
    code: "email_error",
    message: "SMTP unavailable",
  });
  const result = await harness.approvePendingUser(
    { status: "idle", message: "" },
    harness.form,
  );

  assert.equal(result.status, "success");
  assert.match(result.message, /approved, but the password setup email could not be sent/i);
  assert.ok(harness.calls.some((call) => call.type === "update"));
});
