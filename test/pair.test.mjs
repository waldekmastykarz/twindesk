import test from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, mkdirSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import os from "node:os";
import path from "node:path";
import { Library } from "../bridge/pair.mjs";
import { inspectWorkspace, sessionOptions } from "../bridge/sdk.mjs";

function fixture(t, run) {
  const dir = mkdtempSync(path.join(os.tmpdir(), "twindesk-test-"));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const root = path.join(dir, "project"), home = path.join(dir, "private");
  mkdirSync(root);
  const lib = new Library(home, { run }, () => {});
  return { pair: lib.create(root), lib, root, home };
}

test("slow lessons and private follow-ups never block or enter the coding session", async t => {
  const calls = [];
  let release;
  const gate = new Promise(r => { release = r; });
  const { pair } = fixture(t, async (_, lane, prompt, observe) => {
    calls.push([lane, prompt]);
    if (lane === "learn") { await gate; return "lesson content"; }
    observe({ type: "tool.execution_start", data: { toolCallId: "t", toolName: "edit", arguments: { path: "demo.js" } } });
    observe({ type: "tool.execution_complete", data: { toolCallId: "t", success: true, result: { content: "updated demo.js" } } });
    return "coding reply";
  });
  await pair.code("first change");
  pair.ask("PRIVATE-CANARY");
  await pair.code("second change");
  assert.equal(pair.learnCount, 3);
  assert.deepEqual(calls.filter(([l]) => l === "code").map(([, p]) => p), ["first change", "second change"]);
  release();
  await pair.learnTail;
  const learn = calls.filter(([l]) => l === "learn").map(([, p]) => p);
  assert.match(learn[0], /updated demo\.js/);
  assert.match(learn[0], /twin-diagram/);
  assert.match(learn[0], /whatIf/);
  assert.match(learn[1], /PRIVATE-CANARY/);
  assert.match(learn[2], /Teach code turn 2/);
  assert.doesNotMatch(JSON.stringify(pair.evidence(1)), /PRIVATE-CANARY|lesson content/);
  assert.deepEqual(pair.snapshot().missing, []);
});

test("recap failures are visible and retryable after restart without repeating the code change", async t => {
  const { home, pair } = fixture(t, async (_, lane) => {
    if (lane === "learn") throw new Error("model offline");
    return "edited once";
  });
  await pair.code("edit");
  await pair.learnTail;
  assert.match(pair.messages.at(-1).text, /model offline/);
  const restored = new Library(home, { run: async (_, lane) => { assert.equal(lane, "learn"); return "restored lesson"; } }, () => {}).pairs.get(pair.id);
  assert.deepEqual(restored.snapshot().missing, [1]);
  await restored.lesson(1);
  assert.deepEqual(restored.snapshot().missing, []);
  assert.equal(restored.messages.filter(m => m.role === "lesson").length, 1);
  assert.equal(restored.messages.filter(m => m.lane === "code" && m.role === "user").length, 1);
});

test("twin can page live files but cannot escape through a symlink, traverse up, or request command execution", async t => {
  const { pair, lib, root, home } = fixture(t, () => {});
  const text = "a".repeat(13000);
  writeFileSync(path.join(root, "large.txt"), text);
  symlinkSync(home, path.join(root, "alias"));
  assert.equal((await inspectWorkspace(pair.root, "large.txt", 12000)).text, text.slice(12000));
  assert.equal((await inspectWorkspace(pair.root, "large.txt")).nextOffset, 12000);
  assert.equal((await inspectWorkspace(pair.root, path.join(pair.root, "large.txt"), 12000)).text, text.slice(12000));
  await assert.rejects(inspectWorkspace(pair.root, "alias"), /leaves/);
  await assert.rejects(inspectWorkspace(pair.root, "../private"), /leaves/);
  assert.throws(() => lib.create(path.dirname(home)), /separate/);
  const learn = sessionOptions(pair, "learn", assert.fail);
  assert.deepEqual(learn.tools.availableTools, ["custom:read_workspace", "custom:read_turn"]);
  assert.equal(learn.permissions.onRequest({ kind: "shell" }).kind, "reject");
  assert.equal(learn.permissions.onRequest({ kind: "custom-tool", toolName: "other" }).kind, "reject");
  const denied = await learn.tools.definitions[0].handler({ path: home });
  assert.equal(denied.resultType, "failure");
  assert.match(denied.textResultForLlm, /leaves the selected workspace/);
});

test("the confirmed SDK mode follows only the selected Code session, including after resume and revocation", async t => {
  const { home, lib, pair, root } = fixture(t, assert.fail);
  const sibling = lib.create(root);
  const adapter = { setCodeMode: async (target, mode) => {
    assert.equal(target.id, pair.id);
    return { success: true, mode };
  } };
  pair.adapter = adapter;
  const config = (p, lane) => sessionOptions(p, lane, assert.fail);
  assert.equal(config(pair, "code").permissions.mode, "manual");
  await pair.setCodeMode(true);
  const restored = new Library(home, adapter, () => {}).pairs.get(pair.id);
  assert.equal(config(restored, "code").permissions.mode, "allow-all");
  assert.equal(config(sibling, "code").permissions.mode, "manual");
  assert.equal(config(restored, "learn").permissions.onRequest({ kind: "write" }).kind, "reject");
  await restored.setCodeMode(false);
  assert.equal(new Library(home, adapter, () => {}).pairs.get(pair.id).snapshot().allowAll, false);
});

test("a policy refusal does not grant permission, including after restart", async t => {
  const { pair, home } = fixture(t, assert.fail);
  pair.adapter = { setCodeMode: async () => ({ success: false, mode: "manual", reason: "managed_policy" }) };
  await assert.rejects(pair.setCodeMode(true), /managed_policy/);
  assert.equal(pair.snapshot().changingToolMode, false);
  assert.equal(new Library(home, pair.adapter, () => {}).pairs.get(pair.id).allowAll, false);
});

test("tool rows show workspace-relative targets and failures, survive restart, and stay out of the twin's evidence", async t => {
  const { home, pair } = fixture(t, async (_, lane, __, observe) => {
    if (lane === "learn") return "lesson";
    const real = pair.root;
    observe({ type: "tool.execution_start", data: { toolCallId: "a", toolName: "edit", arguments: { path: path.join(real, "src/app.js") } } });
    observe({ type: "tool.execution_complete", data: { toolCallId: "a", success: true, result: { content: "ok" } } });
    observe({ type: "tool.execution_start", data: { toolCallId: "b", toolName: "bash", arguments: { command: "npm  test\n--run" } } });
    observe({ type: "tool.execution_complete", data: { toolCallId: "b", success: false, error: { message: "1 failing" } } });
    observe({ type: "tool.execution_start", data: { toolCallId: "c", toolName: "apply_patch",
      arguments: { input: `*** Begin Patch\n*** Update File: ${path.join(real, "a.js")}\n*** Add File: /elsewhere/b.js\n*** End Patch` } } });
    return "done";
  });
  await pair.code("change it");
  await pair.learnTail;
  const rows = restored => restored.messages.filter(m => m.role === "tool").map(m => [m.text, m.detail, m.ok]);
  const expected = [["edit", "src/app.js", true], ["bash", "npm test --run", false], ["apply_patch", "a.js, /elsewhere/b.js", undefined]];
  assert.deepEqual(rows(pair), expected);
  assert.deepEqual(rows(new Library(home, pair.adapter, () => {}).pairs.get(pair.id)), expected);
  assert.ok(!pair.evidence(1).some(item => item.kind === "tool"));
});
