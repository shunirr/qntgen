#!/usr/bin/env node
import { execFileSync } from "node:child_process";
import { existsSync, readdirSync, readFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, "..");

const errors = [];

function fail(message) {
  errors.push(message);
}

function unquoteYamlScalar(raw) {
  const trimmed = raw.trim();
  if (
    (trimmed.startsWith("'") && trimmed.endsWith("'")) ||
    (trimmed.startsWith('"') && trimmed.endsWith('"'))
  ) {
    return trimmed.slice(1, -1);
  }
  return trimmed;
}

function stripYamlComment(line) {
  let inSingle = false;
  let inDouble = false;
  for (let i = 0; i < line.length; i += 1) {
    const ch = line[i];
    if (ch === "'" && !inDouble) inSingle = !inSingle;
    else if (ch === '"' && !inSingle) inDouble = !inDouble;
    else if (ch === "#" && !inSingle && !inDouble) {
      if (i === 0 || /\s/.test(line[i - 1])) {
        return line.slice(0, i);
      }
    }
  }
  return line;
}

function parseActionsLock(lockPath) {
  const text = readFileSync(lockPath, "utf8");
  const lines = text.split(/\r?\n/);
  const result = { version: null, workflows: new Map(), dependencies: new Map() };
  let section = null;
  let currentWorkflow = null;
  let currentDep = null;
  let inUsesList = false;

  for (const rawLine of lines) {
    const line = rawLine.trimEnd();
    if (!line.trim() || line.trim().startsWith("#")) continue;

    if (/^version:\s*/.test(line)) {
      result.version = unquoteYamlScalar(line.replace(/^version:\s*/, ""));
      section = null;
      continue;
    }
    if (/^workflows:\s*$/.test(line)) {
      section = "workflows";
      currentWorkflow = null;
      continue;
    }
    if (/^dependencies:\s*$/.test(line)) {
      section = "dependencies";
      currentDep = null;
      inUsesList = false;
      continue;
    }

    if (section === "workflows") {
      const wfMatch = line.match(/^ {4}(\S.+):\s*$/);
      if (wfMatch) {
        currentWorkflow = unquoteYamlScalar(wfMatch[1]);
        result.workflows.set(currentWorkflow, []);
        continue;
      }
      const itemMatch = line.match(/^ {8}-\s+(.+?)\s*$/);
      if (itemMatch && currentWorkflow) {
        result.workflows.get(currentWorkflow).push(unquoteYamlScalar(itemMatch[1]));
      }
      continue;
    }

    if (section === "dependencies") {
      const depMatch = line.match(/^ {4}(\S.+):\s*$/);
      if (depMatch) {
        currentDep = unquoteYamlScalar(depMatch[1]);
        inUsesList = false;
        result.dependencies.set(currentDep, { uses: [] });
        continue;
      }
      if (!currentDep) continue;
      if (/^ {8}uses:\s*$/.test(line)) {
        inUsesList = true;
        continue;
      }
      if (inUsesList) {
        const useMatch = line.match(/^ {12}-\s+(.+?)\s*$/);
        if (useMatch) {
          result.dependencies.get(currentDep).uses.push(unquoteYamlScalar(useMatch[1]));
          continue;
        }
        inUsesList = false;
      }
      const kvMatch = line.match(/^ {8}([a-z_]+):\s*(.+?)\s*$/);
      if (kvMatch) {
        result.dependencies.get(currentDep)[kvMatch[1]] = unquoteYamlScalar(kvMatch[2]);
      }
    }
  }
  return result;
}

function verifyGitHubActions() {
  const workflowsDir = path.join(repoRoot, ".github", "workflows");
  if (!existsSync(workflowsDir)) {
    fail("Missing .github/workflows directory.");
    return { workflows: 0, lockedDeps: 0 };
  }

  const workflowFiles = readdirSync(workflowsDir)
    .filter((name) => name.endsWith(".yml") || name.endsWith(".yaml"))
    .sort();
  if (workflowFiles.length === 0) {
    fail("No GitHub workflow YAML files found.");
    return { workflows: 0, lockedDeps: 0 };
  }

  const actionsLockPath = path.join(workflowsDir, "actions.lock");
  if (!existsSync(actionsLockPath)) {
    fail("Missing .github/workflows/actions.lock (run `gh actions-lock`).");
    return { workflows: workflowFiles.length, lockedDeps: 0 };
  }

  const lock = parseActionsLock(actionsLockPath);
  if (!lock.version) {
    fail(".github/workflows/actions.lock is missing top-level version.");
  }

  const lockedDepKeys = new Set(lock.dependencies.keys());
  if (lockedDepKeys.size === 0) {
    fail(".github/workflows/actions.lock has no locked dependencies.");
  }

  for (const [depKey, meta] of lock.dependencies.entries()) {
    if (!/^sha1-[0-9a-f]{40}$/.test(meta.commit ?? "")) {
      fail(`actions.lock dependency ${depKey} has invalid commit SHA: ${meta.commit ?? "<missing>"}`);
    }
    if (!/^[0-9]+$/.test(meta.owner_id ?? "") || !/^[0-9]+$/.test(meta.repo_id ?? "")) {
      fail(`actions.lock dependency ${depKey} is missing numeric owner_id/repo_id provenance.`);
    }
    for (const transitive of meta.uses) {
      if (!lockedDepKeys.has(transitive)) {
        fail(`actions.lock dependency ${depKey} references missing transitive dependency ${transitive}.`);
      }
    }
  }

  for (const fileName of workflowFiles) {
    const relPath = `.github/workflows/${fileName}`;
    const fullPath = path.join(workflowsDir, fileName);
    const content = readFileSync(fullPath, "utf8");
    const lines = content.split(/\r?\n/);

    if (!/^permissions:\s*\{\s*\}\s*$/m.test(content)) {
      fail(`${relPath}: must declare top-level 'permissions: {}' for least privilege.`);
    }
    if (/^\s*pull_request_target\s*:/m.test(content)) {
      fail(`${relPath}: forbidden dangerous trigger 'pull_request_target'.`);
    }

    const lockedForWorkflow = lock.workflows.get(relPath);
    if (!lockedForWorkflow) {
      fail(`${relPath}: missing workflow entry in .github/workflows/actions.lock.`);
    }

    const usedRefs = [];
    for (let i = 0; i < lines.length; i += 1) {
      const cleaned = stripYamlComment(lines[i]);
      const usesMatch = cleaned.match(/^\s*(?:-\s*)?uses:\s*(.+?)\s*$/);
      if (!usesMatch) continue;
      const ref = unquoteYamlScalar(usesMatch[1]);
      if (ref.startsWith("./") || ref.startsWith("$/") || ref.startsWith("docker://")) {
        if (ref.startsWith("docker://") && !/@sha256:[0-9a-f]{64}$/.test(ref)) {
          fail(`${relPath}:${i + 1}: docker action ${ref} must pin a sha256 digest.`);
        }
        continue;
      }
      usedRefs.push({ ref, line: i + 1 });

      if (ref.startsWith("actions/checkout@")) {
        let foundPersistFalse = false;
        const usesIndent = lines[i].search(/\S/);
        for (let j = i + 1; j < lines.length; j += 1) {
          const nextLine = lines[j];
          if (!nextLine.trim() || nextLine.trim().startsWith("#")) continue;
          const nextIndent = nextLine.search(/\S/);
          if (nextIndent < usesIndent || /^\s*-\s/.test(nextLine)) break;
          if (/^\s*persist-credentials:\s*false\s*(?:#.*)?$/.test(nextLine)) {
            foundPersistFalse = true;
            break;
          }
        }
        if (!foundPersistFalse) {
          fail(`${relPath}:${i + 1}: actions/checkout must specify 'persist-credentials: false'.`);
        }
      }
    }

    if (lockedForWorkflow) {
      const lockedSet = new Set(lockedForWorkflow);
      for (const { ref, line } of usedRefs) {
        if (!lockedSet.has(ref)) {
          fail(`${relPath}:${line}: ${ref} is not listed under ${relPath} in actions.lock.`);
        }
        if (!lockedDepKeys.has(ref)) {
          fail(`${relPath}:${line}: ${ref} has no SHA entry under dependencies in actions.lock.`);
        }
      }
      const usedSet = new Set(usedRefs.map((u) => u.ref));
      for (const lockedRef of lockedForWorkflow) {
        if (!usedSet.has(lockedRef)) {
          fail(`${relPath}: stale entry ${lockedRef} in actions.lock.`);
        }
      }
    }
  }

  for (const wfPath of lock.workflows.keys()) {
    if (!existsSync(path.join(repoRoot, wfPath))) {
      fail(`actions.lock references deleted workflow ${wfPath}.`);
    }
  }

  return { workflows: workflowFiles.length, lockedDeps: lockedDepKeys.size };
}

function verifyNodeAndPnpm() {
  const npmrcPath = path.join(repoRoot, ".npmrc");
  if (!existsSync(npmrcPath)) {
    fail("Missing .npmrc at repository root.");
  } else {
    const npmrc = readFileSync(npmrcPath, "utf8");
    if (!/^ignore-dep-scripts=true$/m.test(npmrc)) {
      fail(".npmrc must enforce ignore-dep-scripts=true.");
    }
    if (!/^frozen-lockfile=true$/m.test(npmrc)) {
      fail(".npmrc must enforce frozen-lockfile=true.");
    }
    if (!/^registry=https:\/\/registry\.npmjs\.org\/$/m.test(npmrc)) {
      fail(".npmrc must pin registry=https://registry.npmjs.org/.");
    }
  }

  const rootPkg = JSON.parse(readFileSync(path.join(repoRoot, "package.json"), "utf8"));
  if (rootPkg.packageManager !== "pnpm@9.15.1") {
    fail(`Root package.json packageManager must be pnpm@9.15.1 (found ${rootPkg.packageManager}).`);
  }
  if (rootPkg.devDependencies?.["@informalsystems/quint"] !== "0.35.1") {
    fail("Root package.json must pin @informalsystems/quint to exact 0.35.1.");
  }

  const qntgenPkg = JSON.parse(
    readFileSync(path.join(repoRoot, "packages", "qntgen", "package.json"), "utf8"),
  );
  for (const section of ["dependencies", "peerDependencies", "devDependencies"]) {
    for (const [dep, spec] of Object.entries(qntgenPkg[section] ?? {})) {
      if (!/^\d+\.\d+\.\d+$/.test(spec)) {
        fail(`packages/qntgen/package.json ${section}.${dep} must be an exact version (found ${spec}).`);
      }
    }
  }

  const pnpmLockPath = path.join(repoRoot, "pnpm-lock.yaml");
  if (!existsSync(pnpmLockPath)) {
    fail("Missing pnpm-lock.yaml.");
    return { npmPackages: 0 };
  }

  const pnpmLines = readFileSync(pnpmLockPath, "utf8").split(/\r?\n/);
  let inPackages = false;
  let currentPkg = null;
  let currentHasIntegrity = false;
  let pkgCount = 0;

  const finalizePkg = () => {
    if (currentPkg && !currentHasIntegrity) {
      fail(`pnpm-lock.yaml package '${currentPkg}' is missing cryptographic resolution.integrity hash.`);
    }
  };

  for (const line of pnpmLines) {
    if (/^packages:\s*$/.test(line)) {
      inPackages = true;
      continue;
    }
    if (inPackages && /^[a-zA-Z0-9_-]+:\s*/.test(line)) {
      finalizePkg();
      currentPkg = null;
      inPackages = false;
      continue;
    }
    if (!inPackages) continue;
    if (!line.trim()) continue;

    const pkgMatch = line.match(/^ {2}(.+):\s*$/);
    if (pkgMatch) {
      finalizePkg();
      currentPkg = pkgMatch[1];
      currentHasIntegrity = false;
      pkgCount += 1;
      continue;
    }

    if (currentPkg) {
      if (/^\s+resolution:.*integrity:\s*sha(?:256|384|512)-[A-Za-z0-9+/=]+/.test(line)) {
        currentHasIntegrity = true;
      }
      if (/^\s+resolution:.*tarball:/.test(line)) {
        fail(`pnpm-lock.yaml package '${currentPkg}' uses custom tarball resolution.`);
      }
    }
  }
  finalizePkg();

  if (pkgCount === 0) {
    fail("pnpm-lock.yaml contains zero resolved packages.");
  }

  if (process.version !== "v24.16.0") {
    fail(`Node.js version must be v24.16.0 (found ${process.version}).`);
  }
  const pnpmVersion = execFileSync("pnpm", ["--version"], {
    cwd: repoRoot,
    encoding: "utf8",
  }).trim();
  if (pnpmVersion !== "9.15.1") {
    fail(`pnpm version must be 9.15.1 (found ${pnpmVersion}).`);
  }
  const quintVersion = execFileSync("pnpm", ["exec", "quint", "--version"], {
    cwd: repoRoot,
    encoding: "utf8",
  }).trim();
  if (quintVersion !== "0.35.1") {
    fail(`@informalsystems/quint version must be 0.35.1 (found ${quintVersion}).`);
  }

  return { npmPackages: pkgCount };
}

function findDartPackageDirs() {
  const dirs = [];
  for (const parent of ["packages", "examples", "tests"]) {
    const parentPath = path.join(repoRoot, parent);
    if (!existsSync(parentPath)) continue;
    for (const entry of readdirSync(parentPath, { withFileTypes: true })) {
      if (!entry.isDirectory()) continue;
      const candidate = path.join(parentPath, entry.name);
      if (existsSync(path.join(candidate, "pubspec.yaml"))) {
        dirs.push(path.relative(repoRoot, candidate));
      }
    }
  }
  if (existsSync(path.join(repoRoot, "specs", "pubspec.yaml"))) {
    dirs.push("specs");
  }
  return dirs.sort();
}

function verifyDartPackages() {
  const fvmrcPath = path.join(repoRoot, ".fvmrc");
  if (!existsSync(fvmrcPath)) {
    fail("Missing .fvmrc pinning Flutter 3.35.7 / Dart 3.9.2.");
  } else {
    const fvmrc = JSON.parse(readFileSync(fvmrcPath, "utf8"));
    if (fvmrc.flutter !== "3.35.7") {
      fail(`.fvmrc must pin flutter 3.35.7 (found ${fvmrc.flutter}).`);
    }
  }

  let dartVersion;
  try {
    dartVersion = execFileSync("fvm", ["dart", "--version"], {
      cwd: repoRoot,
      encoding: "utf8",
    }).trim();
  } catch {
    dartVersion = execFileSync("dart", ["--version"], {
      cwd: repoRoot,
      encoding: "utf8",
    }).trim();
  }
  if (!dartVersion.includes("Dart SDK version: 3.9.2 ")) {
    fail(`Dart SDK version must be 3.9.2 (found ${dartVersion}).`);
  }

  const dirs = findDartPackageDirs();
  let lockEntries = 0;

  for (const relDir of dirs) {
    const lockPath = path.join(repoRoot, relDir, "pubspec.lock");
    if (!existsSync(lockPath)) {
      fail(`${relDir}/pubspec.lock is missing (all packages must commit SHA-256 lockfiles).`);
      continue;
    }

    const lines = readFileSync(lockPath, "utf8").split(/\r?\n/);
    let inPackages = false;
    let currentPkg = null;
    let meta = {};

    const finalizeDartPkg = () => {
      if (!currentPkg) return;
      lockEntries += 1;
      if (meta.source === "hosted") {
        if (!/^[0-9a-f]{64}$/.test(meta.sha256 ?? "")) {
          fail(`${relDir}/pubspec.lock '${currentPkg}' is missing a valid 64-hex sha256 content hash.`);
        }
        if (meta.url !== "https://pub.dev") {
          fail(`${relDir}/pubspec.lock '${currentPkg}' uses non-pub.dev hosted url '${meta.url}'.`);
        }
      } else if (meta.source === "git") {
        if (!/^[0-9a-f]{40}$/.test(meta.resolvedRef ?? "")) {
          fail(`${relDir}/pubspec.lock '${currentPkg}' git dependency must pin 40-hex resolved-ref.`);
        }
      } else if (meta.source !== "path" && meta.source !== "sdk") {
        fail(`${relDir}/pubspec.lock '${currentPkg}' has unsupported source '${meta.source}'.`);
      }
    };

    for (const line of lines) {
      if (/^packages:\s*$/.test(line)) {
        inPackages = true;
        continue;
      }
      if (inPackages && /^[a-z]+:\s*/.test(line)) {
        finalizeDartPkg();
        currentPkg = null;
        inPackages = false;
        continue;
      }
      if (!inPackages) continue;

      const pkgMatch = line.match(/^ {2}([A-Za-z0-9_]+):\s*$/);
      if (pkgMatch) {
        finalizeDartPkg();
        currentPkg = pkgMatch[1];
        meta = {};
        continue;
      }
      if (!currentPkg) continue;

      const sourceMatch = line.match(/^ {4}source:\s*(.+?)\s*$/);
      if (sourceMatch) meta.source = unquoteYamlScalar(sourceMatch[1]);
      const shaMatch = line.match(/^ {6}sha256:\s*(.+?)\s*$/);
      if (shaMatch) meta.sha256 = unquoteYamlScalar(shaMatch[1]);
      const urlMatch = line.match(/^ {6}url:\s*(.+?)\s*$/);
      if (urlMatch) meta.url = unquoteYamlScalar(urlMatch[1]);
      const refMatch = line.match(/^ {6}resolved-ref:\s*(.+?)\s*$/);
      if (refMatch) meta.resolvedRef = unquoteYamlScalar(refMatch[1]);
    }
    finalizeDartPkg();
  }

  return { dartDirs: dirs.length, dartLockEntries: lockEntries };
}

const ghaSummary = verifyGitHubActions();
const nodeSummary = verifyNodeAndPnpm();
const dartSummary = verifyDartPackages();

if (errors.length > 0) {
  console.error("Supply-chain verification failed:");
  for (const err of errors) {
    console.error(`  - ${err}`);
  }
  process.exit(1);
}

console.log(
  `Supply-chain verification passed: ` +
    `${ghaSummary.workflows} workflows (${ghaSummary.lockedDeps} SHA-locked GitHub Actions deps), ` +
    `${nodeSummary.npmPackages} npm packages with integrity hashes, ` +
    `${dartSummary.dartDirs} Dart packages (${dartSummary.dartLockEntries} pubspec.lock entries with SHA-256 content hashes).`,
);
