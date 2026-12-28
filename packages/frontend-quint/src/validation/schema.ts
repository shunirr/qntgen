import { readFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { Ajv, type ErrorObject, type ValidateFunction } from "ajv";
import { CompileError, makeDiagnostic, type Diagnostic } from "../diagnostics.js";

let cachedValidator: ValidateFunction | undefined;

function locateSchema(): string {
  const starts: string[] = [];
  try {
    starts.push(path.dirname(fileURLToPath(import.meta.url)));
  } catch {
    // Ignore URL resolution failure.
  }
  starts.push(process.cwd());
  for (const start of starts) {
    let current = path.resolve(start);
    while (true) {
      const candidate = path.join(current, "ir", "schema.json");
      try {
        readFileSync(candidate);
        return candidate;
      } catch {
        // Continue walking upward.
      }
      const parent = path.dirname(current);
      if (parent === current) break;
      current = parent;
    }
  }
  throw new CompileError(
    makeDiagnostic(
      "E_SCHEMA_NOT_FOUND",
      "Unable to locate ir/schema.json; it must exist in the repository root or an ancestor directory.",
    ),
  );
}

function getValidator(): ValidateFunction {
  if (cachedValidator !== undefined) return cachedValidator;
  const schemaPath = locateSchema();
  const schema = JSON.parse(readFileSync(schemaPath, "utf8")) as Record<string, unknown>;
  const ajv = new Ajv({ allErrors: true, strict: false });
  cachedValidator = ajv.compile(schema);
  return cachedValidator;
}

function pathOfError(error: ErrorObject): string {
  const base = error.instancePath === "" ? "/" : error.instancePath;
  if (error.keyword === "additionalProperties" && typeof error.params?.additionalProperty === "string") {
    return `${base}/${error.params.additionalProperty}`;
  }
  if (error.keyword === "required" && typeof error.params?.missingProperty === "string") {
    return `${base}/${error.params.missingProperty}`;
  }
  return base;
}

export function validateSchema(ir: unknown, file?: string): Diagnostic[] {
  const validator = getValidator();
  if (validator(ir)) return [];
  const errors = validator.errors ?? [];
  return errors.map((error: ErrorObject) => {
    const location = pathOfError(error);
    return makeDiagnostic(
      "E_SCHEMA_INVALID",
      `Schema validation failed at ${location}: ${error.message ?? "invalid value"}`,
      {
        file,
        path: location,
      },
    );
  });
}
