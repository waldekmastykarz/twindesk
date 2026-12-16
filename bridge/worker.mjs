import { randomUUID } from "node:crypto";
import { homedir } from "node:os";
import path from "node:path";
import { createInterface } from "node:readline";
import { Library } from "./pair.mjs";
import { Sessions } from "./sdk.mjs";

process.umask(0o077);
const send = data => process.stdout.write(JSON.stringify(data) + "\n");
const waiting = new Map();
const sdk = new Sessions((id, request) => new Promise(resolve => {
  const token = randomUUID();
  waiting.set(token, { id, resolve });
  send({ type: "approval", id, token, detail: JSON.stringify(request, null, 2) });
}));
const library = new Library(path.join(homedir(), "Library/Application Support/TwinDesk"), sdk,
  pair => send({ type: "pair", pair }));
for (const pair of library.pairs.values()) pair.changed();
const input = createInterface({ input: process.stdin, crlfDelay: Infinity });
let ready = false;
let closing = false;

function pending(id, token) {
  const request = waiting.get(token);
  if (!request || request.id !== id) throw new Error("This permission request is no longer active in this session.");
  return request;
}

function decide(id, token, allow) {
  const { resolve } = pending(id, token);
  waiting.delete(token);
  resolve(allow ? { kind: "approve-once", approvedInteractively: true } : { kind: "reject" });
  send({ type: "approvalClosed", token });
}

async function dispatch(cmd) {
  if (!ready) throw new Error("The Copilot runtime is not ready.");
  if (cmd.op === "create") {
    const pair = library.create(cmd.folder);
    pair.changed();
    send({ type: "select", id: pair.id });
    return;
  }
  const pair = library.pairs.get(cmd.id);
  if (!pair) throw new Error("This session does not exist.");
  switch (cmd.op) {
    case "permission": return decide(pair.id, cmd.token, cmd.allow === true);
    case "toolMode":
      if (cmd.token !== undefined) {
        if (cmd.allowAll !== true) throw new Error("Invalid pending-request decision.");
        pending(pair.id, cmd.token);
      }
      await pair.setCodeMode(cmd.allowAll);
      // Only the specific request the user reviewed is approved here. The SDK
      // decides which future requests can run under the session's new mode.
      if (cmd.token !== undefined && waiting.has(cmd.token)) decide(pair.id, cmd.token, true);
      return;
    case "code": return pair.code(cmd.text);
    case "learn": return pair.ask(cmd.text);
    case "retry": return pair.lesson(cmd.turn);
    default: throw new Error("Unknown desktop command.");
  }
}

input.on("line", line => {
  Promise.resolve().then(() => dispatch(JSON.parse(line))).catch(error => send({ type: "error", text: error.message }));
});
async function close() {
  if (closing) return;
  closing = true;
  for (const { resolve } of waiting.values()) resolve({ kind: "reject" });
  await sdk.stop();
  process.exit(0);
}
input.on("close", close);
process.on("SIGTERM", close);
try {
  await sdk.start();
  ready = true;
  send({ type: "ready" });
} catch (error) {
  send({ type: "startupError", text: error.message });
}
