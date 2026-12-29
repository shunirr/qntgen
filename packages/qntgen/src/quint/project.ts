import { existsSync, statSync } from "node:fs";
import path from "node:path";

/** Walk upward from a directory looking for a marker. */
export function findUp(startDir: string, marker: string): string | undefined {
  let current = path.resolve(startDir);
  while (true) {
    if (existsSync(path.join(current, marker))) {
      return current;
    }
    const parent = path.dirname(current);
    if (parent === current) return undefined;
    current = parent;
  }
}

export function findGitRoot(startDir: string): string | undefined {
  return findUp(startDir, ".git");
}

export function isDirectory(target: string): boolean {
  try {
    return statSync(target).isDirectory();
  } catch {
    return false;
  }
}

export function isInsideRoot(root: string, target: string): boolean {
  const relative = path.relative(root, target);
  return (
    relative !== "" &&
    relative !== ".." &&
    !relative.startsWith(`..${path.sep}`) &&
    !path.isAbsolute(relative)
  );
}

/**
 * Convert an absolute path into a project-relative, slash-separated path
 * with no dot segments.
 */
export function toProjectRelativePath(root: string, absolutePath: string): string {
  const relative = path.relative(root, absolutePath);
  if (
    relative === "" ||
    relative === ".." ||
    relative.startsWith(`..${path.sep}`) ||
    path.isAbsolute(relative)
  ) {
    throw new Error(`Path ${absolutePath} is outside project root ${root}`);
  }
  return relative.split(path.sep).join("/");
}

/**
 * Determine the project root used for provenance paths and fingerprints.
 * Prefer the nearest git root containing cwd, then cwd itself, and finally the
 * directory containing the input file when it lives outside the workspace.
 */
export function resolveProjectRoot(cwd: string, inputPath: string): string {
  const resolvedCwd = path.resolve(cwd);
  const gitRoot = findGitRoot(resolvedCwd);
  const candidates = [gitRoot, resolvedCwd].filter(
    (value): value is string => value !== undefined,
  );
  for (const candidate of candidates) {
    if (isInsideRoot(candidate, inputPath) || path.resolve(candidate) === path.resolve(inputPath)) {
      return candidate;
    }
  }
  return path.dirname(path.resolve(inputPath));
}
