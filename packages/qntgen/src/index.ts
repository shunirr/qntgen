import { readFileSync } from "node:fs";
import path from "node:path";
import { CompileError, makeDiagnostic } from "./diagnostics.js";
import { lowerQuintJson, type LowerOptions } from "./lower/index.js";
import { getQuintVersion, runQuintCompile } from "./quint/cli.js";
import { resolveProjectRoot, toProjectRelativePath } from "./quint/project.js";
import type { IrDocument } from "./ir/types.js";
import { validateIr } from "./validation/index.js";
import { generateSwiftFiles, type SwiftFilesOutput, type SwiftGenerationOptions } from "./generators/swift.js";

export interface CompileOptions extends LowerOptions {
  main?: string;
  quintBinary?: string;
  cwd?: string;
}

/**
 * Compile a Quint source file to validated Portable Model IR 0.2.
 * Invokes the pinned Quint CLI as a child process with an argument array and
 * parses its JSON output losslessly.
 */
export function compileQuintFile(
  inputPath: string,
  options: CompileOptions = {},
): IrDocument {
  const cwd = path.resolve(options.cwd ?? process.cwd());
  const absoluteInput = path.resolve(cwd, options.inputPath ?? inputPath);
  const projectRoot = options.projectRoot
    ? path.resolve(options.projectRoot)
    : resolveProjectRoot(cwd, absoluteInput);
  let mainFile: string;
  try {
    mainFile = options.mainFile ?? toProjectRelativePath(projectRoot, absoluteInput);
  } catch (error) {
    throw new CompileError(
      makeDiagnostic(
        "E_INPUT_OUTSIDE_PROJECT",
        `Input file ${absoluteInput} is outside project root ${projectRoot}: ${
          error instanceof Error ? error.message : String(error)
        }`,
        { file: absoluteInput },
      ),
    );
  }
  let sourceBytes: Buffer;
  try {
    sourceBytes = readFileSync(absoluteInput);
  } catch (error) {
    throw new CompileError(
      makeDiagnostic(
        "E_INPUT_NOT_FOUND",
        `Unable to read input file ${absoluteInput}: ${
          error instanceof Error ? error.message : String(error)
        }`,
        { file: mainFile },
      ),
    );
  }

  const compiled = runQuintCompile({
    inputPath: absoluteInput,
    main: options.main,
    cwd,
    file: mainFile,
    quintBinary: options.quintBinary,
  });
  const quintVersion = options.quintVersion ?? getQuintVersion(compiled.binary);

  const ir = lowerQuintJson(compiled.document, {
    ...options,
    module: compiled.main,
    mainFile,
    projectRoot,
    sourcePath: absoluteInput,
    sourceBytes,
    quintVersion,
  });
  return validateIr(ir, { file: mainFile });
}

/**
 * Type-check and subset-check a Quint source file without writing an IR file.
 * Returns the validated Portable Model IR document on success.
 */
export function checkQuintFile(
  inputPath: string,
  options: CompileOptions = {},
): IrDocument {
  return compileQuintFile(inputPath, options);
}

export { lowerQuintJson, type LowerOptions } from "./lower/index.js";
export {
  validateIr,
  validateIrDiagnostics,
  validateSchema,
  type ValidateIrOptions,
} from "./validation/index.js";
export {
  assertNoDuplicateJsonKeys,
  parseJsonLossless,
  parseJsonStrict,
} from "./quint/json.js";
export { computeFingerprint } from "./quint/fingerprint.js";
export { generateSwiftFiles, type SwiftFilesOutput, type SwiftGenerationOptions };
export { CompileError, formatDiagnostic, formatDiagnostics, type Diagnostic } from "./diagnostics.js";
export {
  GENERATOR_VERSION,
  IR_VERSION,
  type IrAction,
  type IrAssignment,
  type IrDefinition,
  type IrDocument,
  type IrExpression,
  type IrMatchCase,
  type IrNamedType,
  type IrParameter,
  type IrStateField,
  type IrTraceInput,
  type IrType,
} from "./ir/types.js";
