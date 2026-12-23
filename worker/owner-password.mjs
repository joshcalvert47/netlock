// Makes the OWNER_PASSWORD_HASH Worker secret without putting the password in
// shell history. Run from the repository root:
//
//   node worker/owner-password.mjs
//
// The password is read from the terminal with echo off. Only the hash is
// printed. Store that output with:
//   wrangler secret put OWNER_PASSWORD_HASH
import { pbkdf2Sync, randomBytes } from "node:crypto";

const ITERATIONS = 100000;

function readHidden(prompt) {
  return new Promise((resolve, reject) => {
    const stdin = process.stdin;
    let value = "";
    let escaped = false;

    const cleanup = () => {
      stdin.removeListener("data", onData);
      stdin.setRawMode(false);
      stdin.pause();
    };
    const onData = (chunk) => {
      for (const ch of String(chunk)) {
        if (escaped) {
          escaped = false;
          if (ch >= "@" && ch <= "~") continue;
        }
        if (ch === "\u001b") {
          escaped = true;
          continue;
        }
        if (ch === "\r" || ch === "\n") {
          cleanup();
          process.stdout.write("\n");
          resolve(value);
          return;
        }
        if (ch === "\u0003") {
          cleanup();
          process.stdout.write("\n");
          reject(new Error("Cancelled."));
          return;
        }
        if (ch === "\u007f" || ch === "\b") {
          value = value.slice(0, -1);
          continue;
        }
        if (ch >= " ") value += ch;
      }
    };

    stdin.setRawMode(true);
    stdin.resume();
    stdin.setEncoding("utf8");
    stdin.on("data", onData);
    process.stdout.write(prompt);
  });
}

async function main() {
  if (!process.stdin.isTTY) {
    console.error("Run this in a terminal so the password is not echoed.");
    process.exit(1);
  }
  const first = await readHidden("Owner password (at least 20 characters): ");
  if (first.length < 20) {
    console.error("Use at least 20 characters.");
    process.exit(1);
  }
  const second = await readHidden("Type it again: ");
  if (first !== second) {
    console.error("The passwords do not match.");
    process.exit(1);
  }
  const salt = randomBytes(16);
  const hash = pbkdf2Sync(first, salt, ITERATIONS, 32, "sha256");
  console.log(`pbkdf2_sha256$${ITERATIONS}$${salt.toString("hex")}$${hash.toString("hex")}`);
}

main().catch((error) => {
  console.error(error.message || "Could not make the hash.");
  process.exit(1);
});
