#!/usr/bin/env node
import { createHash } from "node:crypto";
import { execFileSync, spawnSync } from "node:child_process";
import { existsSync, mkdtempSync, mkdirSync, readFileSync, rmSync } from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const toolchainPath = path.join(repoRoot, "scripts", "apalache-toolchain.json");
const toolchain = JSON.parse(readFileSync(toolchainPath, "utf8"));
const archiveUrl = `https://github.com/apalache-mc/apalache/releases/download/v${toolchain.apalacheVersion}/apalache.tgz`;
const distDir = path.join(os.homedir(), ".quint", `apalache-dist-${toolchain.apalacheVersion}`);
const apalacheBinary = path.join(distDir, "apalache", "bin", "apalache-mc");
const javaVersion = spawnSync("java", ["-version"], { encoding: "utf8" });
const javaOutput = `${javaVersion.stdout ?? ""}\n${javaVersion.stderr ?? ""}`;

if (
  javaVersion.error ||
  javaVersion.status !== 0 ||
  !javaOutput.match(/version "21(?:[.+"])/)
) {
  throw new Error(
    `Apalache ${toolchain.apalacheVersion} requires Java ${toolchain.javaMajor}; ` +
      `found ${javaOutput.trim() || javaVersion.error}`,
  );
}

if (existsSync(apalacheBinary)) {
  process.stdout.write(`Using Apalache ${toolchain.apalacheVersion} from ${apalacheBinary}\n`);
  process.exit(0);
}

const tempDir = mkdtempSync(path.join(os.tmpdir(), "qntgen-apalache-"));
const archivePath = path.join(tempDir, "apalache.tgz");

try {
  execFileSync(
    "curl",
    ["--fail", "--location", "--silent", "--show-error", "--retry", "3", "--output", archivePath, archiveUrl],
    { stdio: "inherit" },
  );

  const archiveSha256 = createHash("sha256").update(readFileSync(archivePath)).digest("hex");
  if (archiveSha256 !== toolchain.apalacheSha256) {
    throw new Error(`Apalache archive SHA-256 mismatch: expected ${toolchain.apalacheSha256}, got ${archiveSha256}`);
  }

  mkdirSync(distDir, { recursive: true });
  execFileSync("tar", ["-xzf", archivePath, "-C", distDir], { stdio: "inherit" });
  if (!existsSync(apalacheBinary)) {
    throw new Error(`Apalache archive did not contain ${apalacheBinary}`);
  }

  process.stdout.write(`Installed Apalache ${toolchain.apalacheVersion}\n`);
} finally {
  rmSync(tempDir, { recursive: true, force: true });
}
