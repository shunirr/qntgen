#!/usr/bin/env node
import { createHash } from "node:crypto";
import { execFileSync } from "node:child_process";
import {
  chmodSync,
  copyFileSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  renameSync,
  rmSync,
} from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const toolchainPath = path.join(repoRoot, "scripts", "quint-evaluator-toolchain.json");
const toolchain = JSON.parse(readFileSync(toolchainPath, "utf8"));
const platformKey = `${process.platform}-${process.arch}`;
const asset = toolchain.assets?.[platformKey];

if (!asset) {
  throw new Error(
    `Unsupported platform/arch for Quint Rust evaluator ${toolchain.evaluatorVersion}: ${platformKey}`,
  );
}

const quintHome = process.env.QUINT_HOME || path.join(os.homedir(), ".quint");
const evaluatorDir = path.join(quintHome, `rust-evaluator-${toolchain.evaluatorVersion}`);
const executablePath = path.join(evaluatorDir, asset.executable);

if (existsSync(executablePath)) {
  process.stdout.write(
    `Using Quint Rust evaluator ${toolchain.evaluatorVersion} from ${executablePath}\n`,
  );
  process.exit(0);
}

const archiveUrl = `https://github.com/quint-co/quint/releases/download/evaluator/${toolchain.evaluatorVersion}/${asset.assetName}`;
const tempDir = mkdtempSync(path.join(os.tmpdir(), "qntgen-quint-eval-"));
const archivePath = path.join(tempDir, asset.assetName);
const extractDir = path.join(tempDir, "extract");

try {
  execFileSync(
    "curl",
    ["--fail", "--location", "--silent", "--show-error", "--retry", "3", "--output", archivePath, archiveUrl],
    { stdio: "inherit" },
  );

  const archiveSha256 = createHash("sha256").update(readFileSync(archivePath)).digest("hex");
  if (archiveSha256 !== asset.sha256) {
    throw new Error(
      `Quint Rust evaluator archive SHA-256 mismatch: expected ${asset.sha256}, got ${archiveSha256}`,
    );
  }

  mkdirSync(extractDir, { recursive: true });
  if (asset.assetName.endsWith(".tar.gz")) {
    execFileSync("tar", ["-xzf", archivePath, "-C", extractDir], { stdio: "inherit" });
  } else if (asset.assetName.endsWith(".zip")) {
    execFileSync("unzip", ["-oq", archivePath, "-d", extractDir], { stdio: "inherit" });
  } else {
    throw new Error(`Unsupported Quint Rust evaluator archive format: ${asset.assetName}`);
  }

  const extractedBinary = path.join(extractDir, asset.executable);
  if (!existsSync(extractedBinary)) {
    throw new Error(`Quint Rust evaluator archive did not contain ${asset.executable}`);
  }

  mkdirSync(evaluatorDir, { recursive: true });
  const stagedBinary = path.join(
    evaluatorDir,
    `.${asset.executable}.${process.pid}.${Date.now()}.tmp`,
  );
  try {
    copyFileSync(extractedBinary, stagedBinary);
    if (process.platform !== "win32") {
      chmodSync(stagedBinary, 0o755);
    }
    renameSync(stagedBinary, executablePath);
  } catch (error) {
    rmSync(stagedBinary, { force: true });
    if (!existsSync(executablePath)) {
      throw error;
    }
  }

  process.stdout.write(
    `Installed Quint Rust evaluator ${toolchain.evaluatorVersion} at ${executablePath}\n`,
  );
} finally {
  rmSync(tempDir, { recursive: true, force: true });
}
