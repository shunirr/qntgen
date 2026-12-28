import { spawnSync } from "node:child_process";
import {
  accessSync,
  constants as fsConstants,
  existsSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  statSync,
} from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { CompileError, makeDiagnostic, type Diagnostic } from "../diagnostics.js";
import { parseJsonLossless } from "./json.js";

export interface QuintCompileRequest {
  inputPath: string;
  main?: string;
  cwd?: string;
  file?: string;
  quintBinary?: string;
}

export interface QuintCompileResult {
  /** Losslessly parsed Quint compile JSON (numbers are native bigints). */
  document: Record<string, unknown>;
  /** Raw Quint compile JSON text. */
  rawText: string;
  /** Effective main module name. */
  main: string;
  /** Resolved path of the quint binary used. */
  binary: string;
}

function isExecutable(file: string): boolean {
  try {
    const stat = statSync(file);
    if (!stat.isFile()) return false;
    accessSync(file, fsConstants.X_OK);
    return true;
  } catch {
    return false;
  }
}

function walkUpForQuint(startDir: string): string | undefined {
  let current = path.resolve(startDir);
  while (true) {
    const candidate = path.join(current, "node_modules", ".bin", "quint");
    if (isExecutable(candidate)) return candidate;
    const parent = path.dirname(current);
    if (parent === current) return undefined;
    current = parent;
  }
}

function searchPathForQuint(): string | undefined {
  const pathEnv = process.env.PATH;
  if (!pathEnv) return undefined;
  for (const dir of pathEnv.split(path.delimiter)) {
    if (dir === "") continue;
    const candidate = path.join(dir, "quint");
    if (isExecutable(candidate)) return candidate;
  }
  return undefined;
}

/**
 * Resolve the pinned Quint CLI executable.
 * Prefers a workspace-local node_modules/.bin/quint found by walking up from
 * cwd and from this package, then falls back to searching PATH.
 */
export function resolveQuintBinary(explicit?: string): string {
  if (explicit !== undefined) {
    if (isExecutable(explicit)) return explicit;
    throw new CompileError(
      makeDiagnostic("E_QUINT_NOT_FOUND", `Quint binary not found or not executable: ${explicit}`),
    );
  }

  const seen = new Set<string>();
  const starts: string[] = [process.cwd()];
  try {
    const moduleDir = path.dirname(fileURLToPath(import.meta.url));
    starts.push(moduleDir);
  } catch {
    // Ignore URL resolution failure and rely on cwd/PATH.
  }
  for (const start of starts) {
    let current = path.resolve(start);
    while (true) {
      if (!seen.has(current)) {
        seen.add(current);
        const candidate = walkUpForQuint(current);
        if (candidate !== undefined) return candidate;
      }
      const parent = path.dirname(current);
      if (parent === current) break;
      current = parent;
    }
  }

  const fromPath = searchPathForQuint();
  if (fromPath !== undefined) return fromPath;

  throw new CompileError(
    makeDiagnostic(
      "E_QUINT_NOT_FOUND",
      "Unable to locate quint. Install @informalsystems/quint or ensure quint is on PATH.",
    ),
  );
}

const versionCache = new Map<string, string>();

/** Query the version reported by the resolved Quint CLI. */
export function getQuintVersion(binary: string): string {
  const cached = versionCache.get(binary);
  if (cached !== undefined) return cached;
  const result = spawnSync(binary, ["--version"], {
    encoding: "utf8",
    maxBuffer: 16 * 1024 * 1024,
  });
  if (result.error) {
    throw new CompileError(
      makeDiagnostic(
        "E_QUINT_FAILED",
        `Failed to execute quint: ${result.error.message}`,
      ),
    );
  }
  if (result.status !== 0) {
    const detail = `${result.stderr ?? ""}${result.stdout ?? ""}`.trim();
    throw new CompileError(
      makeDiagnostic(
        "E_QUINT_FAILED",
        `quint --version failed with exit code ${result.status ?? "null"}${detail ? `: ${detail}` : ""}`,
      ),
    );
  }
  const version = (result.stdout ?? "").trim().split(/\s+/).pop() ?? "";
  if (!/^\d+\.\d+\.\d+/.test(version)) {
    throw new CompileError(
      makeDiagnostic(
        "E_QUINT_FAILED",
        `Unable to determine quint version from output: ${JSON.stringify(result.stdout)}`,
      ),
    );
  }
  versionCache.set(binary, version);
  return version;
}

function asArray(value: unknown): unknown[] {
  return Array.isArray(value) ? value : [];
}

function asRecord(value: unknown): Record<string, unknown> | undefined {
  if (value !== null && typeof value === "object" && !Array.isArray(value)) {
    return value as Record<string, unknown>;
  }
  return undefined;
}

function checkForImports(
  document: Record<string, unknown>,
  file: string | undefined,
  requestedMain: string | undefined,
): string | undefined {
  const modules = asArray(document.modules);
  const diagnostics: Diagnostic[] = [];
  for (const moduleValue of modules) {
    const moduleRecord = asRecord(moduleValue);
    if (!moduleRecord) continue;
    const moduleName = typeof moduleRecord.name === "string" ? moduleRecord.name : undefined;
    for (const declValue of asArray(moduleRecord.declarations)) {
      const decl = asRecord(declValue);
      if (!decl) continue;
      if (decl.kind === "import") {
        const protoName = typeof decl.protoName === "string" ? decl.protoName : "?";
        const defName = typeof decl.defName === "string" ? decl.defName : "*";
        diagnostics.push(
          makeDiagnostic(
            "E_UNSUPPORTED_IMPORT",
            `Import of module "${protoName}" (${defName}) in module "${moduleName ?? "?"}" is not supported until dependency closure hashing is implemented.`,
            {
              file,
              module: moduleName,
              definition: `import ${protoName}`,
              nodeId: typeof decl.id === "number" || typeof decl.id === "bigint" ? Number(decl.id) : undefined,
            },
          ),
        );
      }
    }
  }
  if (diagnostics.length > 0) {
    throw new CompileError(diagnostics);
  }
  const moduleNames = modules
    .map((m) => asRecord(m)?.name)
    .filter((name): name is string => typeof name === "string");
  if (moduleNames.length > 1) {
    const message = `Module imports resolved multiple modules (${moduleNames.join(", ")}); dependency closure lowering is not supported.`;
    throw new CompileError(
      makeDiagnostic("E_UNSUPPORTED_IMPORT", message, {
        file,
        module: requestedMain,
      }),
    );
  }
  return undefined;
}

function diagnosticFromQuintError(
  errorValue: unknown,
  file: string | undefined,
  moduleName: string | undefined,
): Diagnostic {
  const error = asRecord(errorValue) ?? {};
  const explanation =
    typeof error.explanation === "string" ? error.explanation : JSON.stringify(errorValue);
  const locs = asArray(error.locs);
  let source: string | undefined;
  let position: string | undefined;
  const firstLoc = asRecord(locs[0]);
  if (firstLoc) {
    if (typeof firstLoc.source === "string") source = firstLoc.source;
    const start = asRecord(firstLoc.start);
    if (start) {
      const line = start.line;
      const col = start.col;
      if (line !== undefined && col !== undefined) {
        position = `${String(line)}:${String(col)}`;
      }
    }
  }
  const code = /imports an unknown module|QNT405|Module ['"][^'"]+['"] not found/i.test(explanation)
    ? "E_UNSUPPORTED_IMPORT"
    : "E_QUINT_COMPILE_FAILED";
  return makeDiagnostic(code, position ? `${explanation} (at ${position})` : explanation, {
    file: file ?? source,
    module: moduleName,
  });
}

/**
 * Invoke the official Quint CLI with an argument array (no shell) to compile a
 * Quint source file to typed JSON IR, then parse the result losslessly.
 */
export function runQuintCompile(request: QuintCompileRequest): QuintCompileResult {
  const inputPath = path.resolve(request.cwd ?? process.cwd(), request.inputPath);
  if (!existsSync(inputPath)) {
    throw new CompileError(
      makeDiagnostic("E_INPUT_NOT_FOUND", `Input file does not exist: ${inputPath}`, {
        file: request.file ?? inputPath,
      }),
    );
  }

  const binary = resolveQuintBinary(request.quintBinary);
  const tempDir = mkdtempSync(path.join(os.tmpdir(), "quint-codegen-"));
  const outPath = path.join(tempDir, "quint-ir.json");
  const args = ["compile", "--target=json", "--out", outPath];
  if (request.main !== undefined) {
    args.push("--main", request.main);
  }
  args.push(inputPath);

  try {
    const result = spawnSync(binary, args, {
      encoding: "utf8",
      maxBuffer: 64 * 1024 * 1024,
      cwd: request.cwd ?? process.cwd(),
    });
    if (result.error) {
      const code = (result.error as NodeJS.ErrnoException).code;
      throw new CompileError(
        makeDiagnostic(
          code === "ENOENT" ? "E_QUINT_NOT_FOUND" : "E_QUINT_FAILED",
          `Failed to execute quint: ${result.error.message}`,
          { file: request.file },
        ),
      );
    }

    const rawOutput = `${result.stdout ?? ""}\n${result.stderr ?? ""}`.trim();
    if (!existsSync(outPath)) {
      if (request.main !== undefined && /module .* not found/i.test(rawOutput)) {
        throw new CompileError(
          makeDiagnostic("E_UNSUPPORTED_IMPORT", rawOutput, { file: request.file, module: request.main }),
        );
      }
      throw new CompileError(
        makeDiagnostic(
          "E_QUINT_COMPILE_FAILED",
          `quint compile failed with exit code ${result.status ?? "null"}${rawOutput ? `: ${rawOutput}` : ""}`,
          { file: request.file, module: request.main },
        ),
      );
    }

    const rawText = readFileSync(outPath, "utf8");
    let document: Record<string, unknown>;
    try {
      document = parseJsonLossless(rawText, { file: request.file }) as Record<string, unknown>;
    } catch (error) {
      if (error instanceof CompileError) throw error;
      throw new CompileError(
        makeDiagnostic(
          "E_QUINT_COMPILE_FAILED",
          `Unable to parse quint compile output: ${error instanceof Error ? error.message : String(error)}`,
          { file: request.file, module: request.main },
        ),
      );
    }

    const mainFromDocument =
      typeof document.main === "string" && document.main.length > 0 ? document.main : undefined;
    const effectiveMain = request.main ?? mainFromDocument;
    const modules = asArray(document.modules);
    const moduleNames = modules
      .map((m) => asRecord(m)?.name)
      .filter((name): name is string => typeof name === "string");

    // Imports are always rejected before generic compile diagnostics.
    checkForImports(document, request.file, effectiveMain);

    const errors = asArray(document.errors);
    if (result.status !== 0 || errors.length > 0) {
      const diagnostics = errors.map((e) =>
        diagnosticFromQuintError(e, request.file, effectiveMain ?? moduleNames[0]),
      );
      if (diagnostics.length > 0) {
        throw new CompileError(diagnostics);
      }
      const message =
        typeof document.message === "string" && document.message.length > 0
          ? document.message
          : rawOutput;
      if (/module ['"]?[^'"]+['"]? not found/i.test(message)) {
        throw new CompileError(
          makeDiagnostic("E_MODULE_NOT_FOUND", message, {
            file: request.file,
            module: effectiveMain,
          }),
        );
      }
      throw new CompileError(
        makeDiagnostic(
          "E_QUINT_COMPILE_FAILED",
          `quint compile failed with exit code ${result.status ?? "null"}${message ? `: ${message}` : ""}`,
          { file: request.file, module: effectiveMain },
        ),
      );
    }

    if (effectiveMain === undefined) {
      throw new CompileError(
        makeDiagnostic(
          "E_MODULE_NOT_FOUND",
          `Unable to determine main module for ${request.file ?? inputPath}. Pass --main explicitly.`,
          { file: request.file },
        ),
      );
    }
    if (!moduleNames.includes(effectiveMain)) {
      throw new CompileError(
        makeDiagnostic(
          "E_MODULE_NOT_FOUND",
          `Main module "${effectiveMain}" was not found in Quint compile output.`,
          { file: request.file, module: effectiveMain },
        ),
      );
    }

    return { document, rawText, main: effectiveMain, binary };
  } finally {
    rmSync(tempDir, { recursive: true, force: true });
  }
}
