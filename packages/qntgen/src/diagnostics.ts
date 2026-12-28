export interface Diagnostic {
  code: string;
  message: string;
  file?: string;
  module?: string;
  definition?: string;
  nodeId?: string | number;
  path?: string;
}

export interface DiagnosticContext {
  file?: string;
  module?: string;
  definition?: string;
  nodeId?: string | number;
  path?: string;
}

/**
 * Structured compilation error carrying one or more diagnostics.
 * All unsupported or invalid input must be reported through this type.
 */
export class CompileError extends Error {
  readonly diagnostics: Diagnostic[];
  override readonly name = "CompileError";

  constructor(diagnostics: Diagnostic[] | Diagnostic) {
    const list = Array.isArray(diagnostics) ? diagnostics : [diagnostics];
    super(formatDiagnostics(list));
    this.diagnostics = list;
  }
}

export function makeDiagnostic(
  code: string,
  message: string,
  context: DiagnosticContext = {},
): Diagnostic {
  const diagnostic: Diagnostic = { code, message };
  if (context.file !== undefined) diagnostic.file = context.file;
  if (context.module !== undefined) diagnostic.module = context.module;
  if (context.definition !== undefined) diagnostic.definition = context.definition;
  if (context.nodeId !== undefined) diagnostic.nodeId = context.nodeId;
  if (context.path !== undefined) diagnostic.path = context.path;
  return diagnostic;
}

export function formatDiagnostic(diagnostic: Diagnostic): string {
  const parts: string[] = [`error[${diagnostic.code}]: ${diagnostic.message}`];
  const location: string[] = [];
  if (diagnostic.file !== undefined) location.push(`file=${diagnostic.file}`);
  if (diagnostic.module !== undefined) location.push(`module=${diagnostic.module}`);
  if (diagnostic.definition !== undefined) location.push(`definition=${diagnostic.definition}`);
  if (diagnostic.nodeId !== undefined) location.push(`nodeId=${diagnostic.nodeId}`);
  if (diagnostic.path !== undefined) location.push(`path=${diagnostic.path}`);
  if (location.length > 0) {
    parts.push(`  (${location.join(", ")})`);
  }
  return parts.join("\n");
}

export function formatDiagnostics(diagnostics: Diagnostic[]): string {
  return diagnostics.map(formatDiagnostic).join("\n");
}

export function fail(
  code: string,
  message: string,
  context: DiagnosticContext = {},
): never {
  throw new CompileError(makeDiagnostic(code, message, context));
}
