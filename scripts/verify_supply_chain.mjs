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

function isInsideRoot(root, target) {
  const resolvedRoot = path.resolve(root);
  const resolvedTarget = path.resolve(target);
  const rel = path.relative(resolvedRoot, resolvedTarget);
  return (
    rel !== "" &&
    rel !== ".." &&
    !rel.startsWith(`..${path.sep}`) &&
    !path.isAbsolute(rel)
  );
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
        if (result.workflows.has(currentWorkflow)) {
          fail(`actions.lock contains duplicate workflow key ${currentWorkflow}.`);
          currentWorkflow = null;
          continue;
        }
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
        if (result.dependencies.has(currentDep)) {
          fail(`actions.lock contains duplicate dependency key ${currentDep}.`);
          currentDep = null;
          inUsesList = false;
          continue;
        }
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

function verifyWorkflowPermissions(relPath, lines) {
  let inJobs = false;
  let currentJob = null;
  let jobIndent = -1;
  let jobPermissions = null;

  const finalizeJob = () => {
    if (!currentJob) return;
    if (!jobPermissions) {
      fail(`${relPath}: job '${currentJob}' must explicitly declare permissions.`);
    }
  };

  for (let i = 0; i < lines.length; i += 1) {
    const cleaned = stripYamlComment(lines[i]);
    if (!cleaned.trim()) continue;
    const indent = cleaned.search(/\S/);
    const trimmed = cleaned.trim();

    if (indent === 0) {
      finalizeJob();
      currentJob = null;
      jobPermissions = null;
      inJobs = trimmed === "jobs:";
      continue;
    }
    if (!inJobs) continue;

    if (indent === 2 && /^[A-Za-z0-9_-]+:\s*$/.test(trimmed)) {
      finalizeJob();
      currentJob = trimmed.slice(0, -1);
      jobIndent = indent;
      jobPermissions = null;
      continue;
    }

    if (currentJob && indent === jobIndent + 2) {
      if (trimmed === "permissions:") {
        jobPermissions = { scopes: new Map(), indent };
        continue;
      }
      const inlinePerm = trimmed.match(/^permissions:\s*(.+)$/);
      if (inlinePerm) {
        if (inlinePerm[1].trim() === "{}") {
          jobPermissions = { scopes: new Map(), indent, closed: true };
        } else {
          fail(`${relPath}:${i + 1}: job '${currentJob}' uses unsafe inline permissions '${inlinePerm[1]}'.`);
          jobPermissions = { scopes: new Map(), indent, closed: true };
        }
        continue;
      }
      if (jobPermissions && indent <= jobPermissions.indent) {
        // Done parsing permissions block.
        jobPermissions = { ...jobPermissions, closed: true };
      }
    }

    if (jobPermissions && !jobPermissions.closed && indent > jobPermissions.indent) {
      if (indent !== jobPermissions.indent + 2) {
        fail(`${relPath}:${i + 1}: job '${currentJob}' permissions must use a flat mapping.`);
        continue;
      }
      const scopeMatch = trimmed.match(/^([a-z-]+):\s*(.+)$/);
      if (!scopeMatch) {
        fail(`${relPath}:${i + 1}: job '${currentJob}' has malformed permissions mapping.`);
        continue;
      }
      const scope = scopeMatch[1];
      const level = unquoteYamlScalar(scopeMatch[2]);
      jobPermissions.scopes.set(scope, level);
      const allowedScope = relPath === ".github/workflows/full-regression.yml" && currentJob === "changes"
        ? "actions"
        : "contents";
      if (scope !== allowedScope || level !== "read") {
        fail(`${relPath}:${i + 1}: job '${currentJob}' permission '${scope}: ${level}' is disallowed; only '${allowedScope}: read' is permitted.`);
      }
    }
  }
  finalizeJob();
}

function verifyCheckoutPersistCredentialsFalse(relPath, lines, usesLineIndex) {
  const usesIndent = lines[usesLineIndex].search(/\S/);
  let inWith = false;
  let withIndent = -1;
  let withChildIndent = -1;
  let persistValueCount = 0;
  let persistIsFalse = false;
  const finishWithBlock = () => {
    if (persistValueCount === 1 && persistIsFalse) return true;
    fail(`${relPath}:${usesLineIndex + 1}: actions/checkout must set 'persist-credentials: false' exactly once as a direct child of 'with:'.`);
    return false;
  };
  for (let j = usesLineIndex + 1; j < lines.length; j += 1) {
    const cleaned = stripYamlComment(lines[j]);
    if (!cleaned.trim()) continue;
    const nextIndent = cleaned.search(/\S/);
    const trimmed = cleaned.trim();
    if (nextIndent < usesIndent || (nextIndent <= usesIndent && trimmed.startsWith("-"))) {
      break;
    }
    if (nextIndent === usesIndent) {
      if (inWith && !finishWithBlock()) return false;
      if (trimmed === "with:") {
        inWith = true;
        withIndent = nextIndent;
        withChildIndent = -1;
        persistValueCount = 0;
        persistIsFalse = false;
      } else {
        inWith = false;
      }
      continue;
    }
    if (inWith && nextIndent > withIndent) {
      if (withChildIndent === -1) withChildIndent = nextIndent;
      if (nextIndent === withChildIndent) {
        const persistMatch = trimmed.match(/^persist-credentials:\s*(.+)$/);
        if (persistMatch) {
          persistValueCount += 1;
          persistIsFalse = unquoteYamlScalar(persistMatch[1]) === "false";
        }
      }
    }
  }
  if (inWith && finishWithBlock()) return true;
  if (!inWith) {
    fail(`${relPath}:${usesLineIndex + 1}: actions/checkout must specify 'persist-credentials: false' inside 'with:'.`);
  }
  return false;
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
    if (!meta.ref || meta.ref.trim().length === 0) {
      fail(`actions.lock dependency ${depKey} is missing the upstream ref associated with its SHA pin.`);
    }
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
    verifyWorkflowPermissions(relPath, lines);

    const lockedForWorkflow = lock.workflows.get(relPath);
    if (!lockedForWorkflow) {
      fail(`${relPath}: missing workflow entry in .github/workflows/actions.lock.`);
    }

    const usedRefs = [];
    for (let i = 0; i < lines.length; i += 1) {
      const cleaned = stripYamlComment(lines[i]);
      const imageMatch = cleaned.match(/^\s*image:\s*(.+?)\s*$/);
      if (imageMatch) {
        const img = unquoteYamlScalar(imageMatch[1]);
        if (!/@sha256:[0-9a-f]{64}$/.test(img)) {
          fail(`${relPath}:${i + 1}: container/service image '${img}' must pin a sha256 digest.`);
        }
      }

      const usesMatch = cleaned.match(/^\s*(?:-\s*)?uses:\s*(.+?)\s*$/);
      if (!usesMatch) continue;
      const ref = unquoteYamlScalar(usesMatch[1]);
      if (ref.startsWith("./")) {
        fail(`${relPath}:${i + 1}: unpinned local action '${ref}' is disallowed (actions.lock does not lock './').`);
        continue;
      }
      if (ref.startsWith("$/")) {
        fail(`${relPath}:${i + 1}: repository-local action '${ref}' is unexpected without audit.`);
        continue;
      }
      if (ref.startsWith("docker://")) {
        if (!/@sha256:[0-9a-f]{64}$/.test(ref)) {
          fail(`${relPath}:${i + 1}: docker action ${ref} must pin a sha256 digest.`);
        }
        continue;
      }
      usedRefs.push({ ref, line: i + 1 });

      if (ref.startsWith("actions/checkout@")) {
        verifyCheckoutPersistCredentialsFalse(relPath, lines, i);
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

function parseNpmrcStrict(npmrcPath) {
  const entries = new Map();
  const lines = readFileSync(npmrcPath, "utf8").split(/\r?\n/);
  for (let i = 0; i < lines.length; i += 1) {
    const trimmed = lines[i].trim();
    if (!trimmed || trimmed.startsWith("#") || trimmed.startsWith(";")) continue;
    const eqIdx = trimmed.indexOf("=");
    if (eqIdx <= 0) {
      fail(`.npmrc:${i + 1}: malformed config line '${trimmed}'.`);
      continue;
    }
    const key = trimmed.slice(0, eqIdx).trim();
    const value = trimmed.slice(eqIdx + 1).trim();
    if (key.endsWith(":registry")) {
      fail(`.npmrc:${i + 1}: scoped registry override '${key}' is disallowed.`);
    }
    if (entries.has(key)) {
      fail(`.npmrc:${i + 1}: duplicate key '${key}' is disallowed.`);
    }
    entries.set(key, value);
  }
  return entries;
}

function verifyPackageJsonManifest(relPath, pkg, { isPublishable }) {
  for (const section of ["dependencies", "peerDependencies", "devDependencies", "optionalDependencies"]) {
    for (const [dep, spec] of Object.entries(pkg[section] ?? {})) {
      if (!/^\d+\.\d+\.\d+$/.test(String(spec))) {
        fail(`${relPath}: ${section}.${dep} must be an exact version (found ${spec}).`);
      }
    }
  }
  for (const hook of ["preinstall", "install", "postinstall", "prepare", "prepack"]) {
    if (pkg.scripts?.[hook]) {
      fail(`${relPath}: unexpected package lifecycle script '${hook}'.`);
    }
  }
  const expectedOverrides = relPath === "package.json" ? { tar: "8.2.3" } : {};
  const overrides = pkg.pnpm?.overrides ?? {};
  if (JSON.stringify(Object.fromEntries(Object.entries(overrides).sort())) !== JSON.stringify(expectedOverrides)) {
    fail(`${relPath}: pnpm.overrides must exactly match the reviewed security overrides.`);
  }
  if (pkg.pnpm?.patchedDependencies && Object.keys(pkg.pnpm.patchedDependencies).length > 0) {
    fail(`${relPath}: unexpected pnpm.patchedDependencies entries.`);
  }
  if (isPublishable) {
    const pkgDir = path.dirname(path.join(repoRoot, relPath));
    if (!existsSync(path.join(pkgDir, "LICENSE"))) {
      fail(`${relPath}: publishable npm package directory must contain LICENSE.`);
    }
    if (!existsSync(path.join(pkgDir, "README.md"))) {
      fail(`${relPath}: publishable npm package directory must contain README.md.`);
    }
    if (!pkg.repository?.url || !String(pkg.repository.url).includes("github.com/shunirr/qntgen")) {
      fail(`${relPath}: publishable npm package must declare repository.url for provenance.`);
    }
  }
}

function verifyNodeAndPnpm() {
  const npmrcPath = path.join(repoRoot, ".npmrc");
  if (!existsSync(npmrcPath)) {
    fail("Missing .npmrc at repository root.");
  } else {
    const npmrc = parseNpmrcStrict(npmrcPath);
    if (npmrc.get("ignore-dep-scripts") !== "true") {
      fail(`.npmrc must set ignore-dep-scripts=true (got ${npmrc.get("ignore-dep-scripts") ?? "<unset>"}).`);
    }
    if (npmrc.get("frozen-lockfile") !== "true") {
      fail(`.npmrc must set frozen-lockfile=true (got ${npmrc.get("frozen-lockfile") ?? "<unset>"}).`);
    }
    if (npmrc.get("registry") !== "https://registry.npmjs.org/") {
      fail(`.npmrc must pin registry=https://registry.npmjs.org/ (got ${npmrc.get("registry") ?? "<unset>"}).`);
    }
  }

  const rootPkg = JSON.parse(readFileSync(path.join(repoRoot, "package.json"), "utf8"));
  if (rootPkg.packageManager !== "pnpm@9.15.1") {
    fail(`Root package.json packageManager must be pnpm@9.15.1 (found ${rootPkg.packageManager}).`);
  }
  if (rootPkg.devDependencies?.["@informalsystems/quint"] !== "0.35.1") {
    fail("Root package.json must pin @informalsystems/quint to exact 0.35.1.");
  }
  verifyPackageJsonManifest("package.json", rootPkg, { isPublishable: false });

  const qntgenPkg = JSON.parse(
    readFileSync(path.join(repoRoot, "packages", "qntgen", "package.json"), "utf8"),
  );
  verifyPackageJsonManifest("packages/qntgen/package.json", qntgenPkg, { isPublishable: true });

  const pnpmLockPath = path.join(repoRoot, "pnpm-lock.yaml");
  if (!existsSync(pnpmLockPath)) {
    fail("Missing pnpm-lock.yaml.");
    return { npmPackages: 0 };
  }

  const pnpmLines = readFileSync(pnpmLockPath, "utf8").split(/\r?\n/);
  let topSection = null;
  let currentPkg = null;
  let currentPkgLines = [];
  let pkgCount = 0;
  const lockOverrides = new Map();

  const finalizePkg = () => {
    if (!currentPkg) return;
    const block = currentPkgLines.join("\n");
    if (!/integrity:\s*sha(?:256|384|512)-[A-Za-z0-9+/=]+/.test(block)) {
      fail(`pnpm-lock.yaml package '${currentPkg}' is missing cryptographic resolution.integrity hash.`);
    }
    if (/\btarball\s*:/.test(block)) {
      fail(`pnpm-lock.yaml package '${currentPkg}' uses custom tarball resolution.`);
    }
  };

  for (const line of pnpmLines) {
    if (/^[a-zA-Z0-9_-]+:\s*/.test(line)) {
      if (topSection === "packages") {
        finalizePkg();
        currentPkg = null;
        currentPkgLines = [];
      }
      topSection = line.split(":")[0];
      if (topSection === "patchedDependencies") {
        fail(`pnpm-lock.yaml top-level '${topSection}' section is disallowed without audit.`);
      }
      continue;
    }

    if (topSection === "packages") {
      if (!line.trim()) continue;
      const pkgMatch = line.match(/^ {2}(\S.+):\s*$/);
      if (pkgMatch) {
        finalizePkg();
        currentPkg = pkgMatch[1];
        currentPkgLines = [];
        pkgCount += 1;
        continue;
      }
      if (currentPkg) {
        currentPkgLines.push(line);
      }
    } else if (topSection === "snapshots") {
      if (/\btarball\s*:/.test(line)) {
        fail(`pnpm-lock.yaml snapshots section contains custom tarball override: ${line.trim()}`);
      }
    } else if (topSection === "overrides" && line.trim()) {
      const overrideMatch = line.match(/^ {2}([^\s:]+):\s*(\S.*?)\s*$/);
      if (!overrideMatch) {
        fail(`pnpm-lock.yaml has malformed security overrides entry: ${line.trim()}`);
      } else {
        const [, name, version] = overrideMatch;
        if (lockOverrides.has(name)) {
          fail(`pnpm-lock.yaml has duplicate override '${name}'.`);
        }
        lockOverrides.set(name, version);
      }
    }
  }
  if (topSection === "packages") {
    finalizePkg();
  }

  if (pkgCount === 0) {
    fail("pnpm-lock.yaml contains zero resolved packages.");
  }
  if (lockOverrides.size !== 1 || lockOverrides.get("tar") !== "8.2.3") {
    fail("pnpm-lock.yaml overrides must exactly pin tar to the reviewed patched release 8.2.3.");
  }

  if (process.version !== "v24.16.0") {
    fail(`Node.js version must be v24.16.0 (found ${process.version}).`);
  }
  try {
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
  } catch (error) {
    fail(`Failed to run pnpm/quint toolchain verification: ${error instanceof Error ? error.message : String(error)}`);
  }

  return { npmPackages: pkgCount };
}

function verifyApalacheToolchain() {
  const manifestPath = path.join(repoRoot, "scripts", "apalache-toolchain.json");
  if (!existsSync(manifestPath)) {
    fail("Missing scripts/apalache-toolchain.json.");
    return;
  }

  let toolchain;
  try {
    toolchain = JSON.parse(readFileSync(manifestPath, "utf8"));
  } catch (error) {
    fail(
      `Invalid scripts/apalache-toolchain.json: ${error instanceof Error ? error.message : String(error)}`,
    );
    return;
  }

  if (toolchain.javaMajor !== 21) {
    fail(`Apalache Java major must be pinned to 21 (found ${toolchain.javaMajor ?? "<missing>"}).`);
  }
  if (toolchain.apalacheVersion !== "0.62.4") {
    fail(`Apalache must be pinned to 0.62.4 (found ${toolchain.apalacheVersion ?? "<missing>"}).`);
  }
  if (!/^[0-9a-f]{64}$/.test(toolchain.apalacheSha256 ?? "")) {
    fail("Apalache archive must have a lowercase 64-character SHA-256 pin.");
  }

  const workflowPath = path.join(repoRoot, ".github", "workflows", "full-regression.yml");
  const workflow = readFileSync(workflowPath, "utf8");
  if (
    !workflow.includes("actions/setup-java@v6.3.0") ||
    !workflow.includes("java-version: '21'")
  ) {
    fail("CI must install Java 21 using actions/setup-java@v6.3.0 for Apalache verification.");
  }
}

function verifyQuintEvaluatorToolchain() {
  const manifestPath = path.join(repoRoot, "scripts", "quint-evaluator-toolchain.json");
  if (!existsSync(manifestPath)) {
    fail("Missing scripts/quint-evaluator-toolchain.json.");
    return;
  }

  let toolchain;
  try {
    toolchain = JSON.parse(readFileSync(manifestPath, "utf8"));
  } catch (error) {
    fail(
      `Invalid scripts/quint-evaluator-toolchain.json: ${error instanceof Error ? error.message : String(error)}`,
    );
    return;
  }

  if (toolchain.evaluatorVersion !== "v0.8.0") {
    fail(
      `Quint Rust evaluator must be pinned to v0.8.0 (found ${toolchain.evaluatorVersion ?? "<missing>"}).`,
    );
  }

  const requiredTargets = [
    "darwin-arm64",
    "darwin-x64",
    "linux-arm64",
    "linux-x64",
    "win32-x64",
  ];
  for (const target of requiredTargets) {
    const asset = toolchain.assets?.[target];
    if (!asset || typeof asset !== "object") {
      fail(`scripts/quint-evaluator-toolchain.json is missing asset entry for ${target}.`);
      continue;
    }
    if (!asset.assetName || !asset.executable) {
      fail(`scripts/quint-evaluator-toolchain.json asset ${target} must declare assetName and executable.`);
    }
    if (!/^[0-9a-f]{64}$/.test(asset.sha256 ?? "")) {
      fail(`scripts/quint-evaluator-toolchain.json asset ${target} must have a lowercase 64-character SHA-256 pin.`);
    }
  }
}

function findDartPackageDirs() {
  const dirs = [];
  const skip = new Set(["node_modules", ".dart_tool", ".fvm", "build", "dist", ".git"]);
  const walk = (dir) => {
    for (const entry of readdirSync(dir, { withFileTypes: true })) {
      if (entry.isSymbolicLink() || skip.has(entry.name)) continue;
      const full = path.join(dir, entry.name);
      if (entry.isDirectory()) {
        walk(full);
      } else if (entry.name === "pubspec.yaml") {
        dirs.push(path.relative(repoRoot, dir) || ".");
      }
    }
  };
  walk(repoRoot);
  return dirs.sort();
}

function verifyPubspecYaml(relDir) {
  const pubspecPath = path.join(repoRoot, relDir, "pubspec.yaml");
  const lines = readFileSync(pubspecPath, "utf8").split(/\r?\n/);
  for (let i = 0; i < lines.length; i += 1) {
    const cleaned = stripYamlComment(lines[i]);
    if (!cleaned.trim()) continue;
    const indent = cleaned.search(/\S/);
    const trimmed = cleaned.trim();
    if (indent === 0 && /^dependency_overrides\s*:/.test(trimmed)) {
      fail(`${relDir}/pubspec.yaml:${i + 1}: dependency_overrides is disallowed.`);
    }
    if (/^git\s*:/.test(trimmed)) {
      fail(`${relDir}/pubspec.yaml:${i + 1}: git dependency is disallowed.`);
    }
    if (/^hosted\s*:/.test(trimmed)) {
      const val = trimmed.replace(/^hosted\s*:\s*/, "");
      if (val && unquoteYamlScalar(val) !== "https://pub.dev") {
        fail(`${relDir}/pubspec.yaml:${i + 1}: custom hosted registry '${val}' is disallowed.`);
      }
    }
    const urlMatch = trimmed.match(/^url\s*:\s*(.+)$/);
    if (urlMatch && unquoteYamlScalar(urlMatch[1]) !== "https://pub.dev") {
      fail(`${relDir}/pubspec.yaml:${i + 1}: custom hosted url '${urlMatch[1]}' is disallowed.`);
    }
  }
}

function verifyDartPackages() {
  const fvmrcPath = path.join(repoRoot, ".fvmrc");
  if (!existsSync(fvmrcPath)) {
    fail("Missing .fvmrc pinning Flutter 3.41.9 / Dart 3.11.5.");
  } else {
    const fvmrc = JSON.parse(readFileSync(fvmrcPath, "utf8"));
    if (fvmrc.flutter !== "3.41.9") {
      fail(`.fvmrc must pin flutter 3.41.9 (found ${fvmrc.flutter}).`);
    }
  }

  let dartVersion = null;
  try {
    dartVersion = execFileSync("fvm", ["dart", "--version"], {
      cwd: repoRoot,
      encoding: "utf8",
    }).trim();
  } catch {
    try {
      dartVersion = execFileSync("dart", ["--version"], {
        cwd: repoRoot,
        encoding: "utf8",
      }).trim();
    } catch (error) {
      fail(`Unable to run 'fvm dart --version' or 'dart --version': ${error instanceof Error ? error.message : String(error)}`);
    }
  }
  if (dartVersion !== null && !dartVersion.includes("Dart SDK version: 3.11.5 ")) {
    fail(`Dart SDK version must be 3.11.5 (found ${dartVersion}).`);
  }

  const dirs = findDartPackageDirs();
  if (dirs.length === 0) {
    fail("No Dart pubspec.yaml packages found.");
  }
  let lockEntries = 0;

  for (const relDir of dirs) {
    verifyPubspecYaml(relDir);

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
      } else if (meta.source === "path") {
        if (!meta.path || !isInsideRoot(repoRoot, path.resolve(repoRoot, relDir, meta.path))) {
          fail(`${relDir}/pubspec.lock '${currentPkg}' path dependency '${meta.path ?? "<missing>"}' escapes repository root.`);
        }
      } else if (meta.source === "git") {
        fail(`${relDir}/pubspec.lock '${currentPkg}' uses disallowed git dependency.`);
      } else if (meta.source !== "sdk") {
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
      const pathMatch = line.match(/^ {6}path:\s*(.+?)\s*$/);
      if (pathMatch) meta.path = unquoteYamlScalar(pathMatch[1]);
      const refMatch = line.match(/^ {6}resolved-ref:\s*(.+?)\s*$/);
      if (refMatch) meta.resolvedRef = unquoteYamlScalar(refMatch[1]);
    }
    finalizeDartPkg();
  }

  return { dartDirs: dirs.length, dartLockEntries: lockEntries };
}

const ghaSummary = verifyGitHubActions();
const nodeSummary = verifyNodeAndPnpm();
verifyApalacheToolchain();
verifyQuintEvaluatorToolchain();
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
    `Java 21 / Apalache 0.62.4 toolchain pins, ` +
    `${dartSummary.dartDirs} Dart packages (${dartSummary.dartLockEntries} pubspec.lock entries with SHA-256 content hashes).`,
);
