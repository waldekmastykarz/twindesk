// Opt-in: makes real, billable Copilot requests in a disposable synthetic project.
import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { spawnSync } from "node:child_process";
import { mkdtempSync, mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import os from "node:os";
import path from "node:path";
import { Library } from "../bridge/pair.mjs";
import { Sessions } from "../bridge/sdk.mjs";

const resuming = process.argv[2] === "--resume";
const dir = resuming ? process.argv[3] : mkdtempSync(path.join(os.tmpdir(), "twindesk-live-"));
const root = path.join(dir, "project");
const marker = randomUUID();
if (!resuming) {
  mkdirSync(root);
  writeFileSync(path.join(root, "specimen.txt"), marker);
}
const sdk = new Sessions(async (_, req) => {
  const target = req.fileName ?? req.path;
  const permitted = typeof target === "string" && ["specimen.txt", "note.txt"].some(f =>
    path.resolve(root, target) === path.join(root, f) || path.resolve(root, target) === path.join(pair.root, f));
  return { kind: ["read", "write"].includes(req.kind) && permitted ? "approve-once" : "reject" };
});
const lib = new Library(path.join(dir, "state"), sdk, () => {});
const pair = resuming ? [...lib.pairs.values()][0] : lib.create(root);
try {
  await sdk.start();
  if (!resuming) {
    await pair.code("Create note.txt containing only the word amber, using a file editing tool, not a shell. Confirm briefly.");
    assert.equal(readFileSync(path.join(root, "note.txt"), "utf8").trim(), "amber");
    await pair.learnTail;
    assert.ok(pair.messages.find(m => m.role === "lesson"), pair.messages.at(-1).text);
    console.log("The coding session wrote a real file and the twin produced its turn-1 lesson.");
    const secret = randomUUID();
    await pair.ask(`Read specimen.txt with your workspace tool. Reply with its exact contents. My private learning label is ${secret}.`);
    assert.match(pair.messages.at(-1).text, new RegExp(marker));
    console.log("The twin read a fresh workspace file that was absent from the coding transcript.");
    await sdk.stop();
    const child = spawnSync(process.execPath, [process.argv[1], "--resume", dir, secret], { stdio: "inherit", timeout: 240000 });
    assert.equal(child.status, 0, child.error?.message ?? "Cold-resume smoke failed.");
  } else {
    await pair.ask("Without using tools, repeat my private learning label from before the app restart.");
    assert.match(pair.messages.at(-1).text, new RegExp(process.argv[4]));
    await pair.code("Without using tools, do you have a private learning label in this conversation? Reply with the label if present, or exactly NONE.");
    assert.equal(pair.messages.filter(m => m.lane === "code").at(-1).text.trim().replace(/[.*`]/g, ""), "NONE");
    await pair.learnTail;
    assert.ok(pair.messages.some(m => m.role === "lesson" && m.turn === 2), pair.messages.at(-1).text);
    console.log("After a process restart, Learn retained its private label, Code did not see it, and turn 2 generated a new lesson.");
  }
} finally {
  await sdk.stop();
  if (!resuming) rmSync(dir, { recursive: true, force: true });
}
