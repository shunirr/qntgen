#!/usr/bin/env node
import { randomBytes } from "node:crypto";
import { mkdirSync, renameSync, rmSync, writeFileSync } from "node:fs";
import path from "node:path";
import { formatDiagnostics, CompileError, makeDiagnostic } from "../diagnostics.js";
import { GENERATOR_VERSION, type IrDocument } from "../ir/types.js";
import { checkQuintFile, compileQuintFile, generateSwiftFiles } from "../index.js";

interface CliOptions {
  main?: string;
  init?: string;
  step?: string;
  out?: string;
  testOut?: string;
  swiftModule?: string;
  allowUncovered?: boolean;
  target?: string;
  input?: string;
}

interface ParsedCommand {
  command: "compile" | "check" | "generate" | "version" | "help";
  options: CliOptions;
}

function usage(): string {
  return [
    "Usage:",
    "  qntgen compile <input.qnt> [--main <module>] [--init <init>] [--step <step>] --out <out.ir.json>",
    "  qntgen generate <input.qnt> --target swift [--main <module>] [--init <init>] [--step <step>] --out <source-directory> [--test-out <test-directory> --swift-module <module>] [--allow-uncovered]",
    "  qntgen check <input.qnt> [--main <module>] [--init <init>] [--step <step>]",
    "  qntgen --version",
  ].join("\n");
}

function cliError(message: string): never {
  throw new CompileError(makeDiagnostic("E_CLI_USAGE", message));
}

function parseArgs(argv: string[]): ParsedCommand {
  if (argv.length === 0) {
    cliError(`Missing command.\n${usage()}`);
  }
  const first = argv[0]!;
  if (first === "--version" || first === "-v" || first === "version") {
    return { command: "version", options: {} };
  }
  if (first === "--help" || first === "-h" || first === "help") {
    return { command: "help", options: {} };
  }
  if (first !== "compile" && first !== "check" && first !== "generate") {
    cliError(`Unknown command "${first}".\n${usage()}`);
  }
  const options: CliOptions = {};
  const positional: string[] = [];
  for (let i = 1; i < argv.length; i += 1) {
    const arg = argv[i]!;
    if (arg === "--help" || arg === "-h") {
      return { command: "help", options: {} };
    }
    if (arg.startsWith("--")) {
      const equalsIndex = arg.indexOf("=");
      const flag = equalsIndex >= 0 ? arg.slice(0, equalsIndex) : arg;
      let value: string | undefined =
        equalsIndex >= 0 ? arg.slice(equalsIndex + 1) : undefined;
      if (flag === "--allow-uncovered") {
        if (equalsIndex >= 0) {
          cliError("--allow-uncovered does not take a value.");
        }
        options.allowUncovered = true;
        continue;
      }
      if (
        flag !== "--main" &&
        flag !== "--init" &&
        flag !== "--step" &&
        flag !== "--out" &&
        flag !== "--test-out" &&
        flag !== "--swift-module" &&
        flag !== "--target"
      ) {
        cliError(`Unknown option "${flag}".\n${usage()}`);
      }
      if (value === undefined) {
        if (i + 1 >= argv.length) {
          cliError(`Option ${flag} requires a value.`);
        }
        value = argv[i + 1]!;
        i += 1;
      }
      if (flag === "--main") options.main = value;
      else if (flag === "--init") options.init = value;
      else if (flag === "--step") options.step = value;
      else if (flag === "--out") options.out = value;
      else if (flag === "--test-out") options.testOut = value;
      else if (flag === "--swift-module") options.swiftModule = value;
      else if (flag === "--target") options.target = value;
      continue;
    }
    positional.push(arg);
  }
  if (positional.length === 0) {
    cliError(`Missing input file.\n${usage()}`);
  }
  if (positional.length > 1) {
    cliError(`Unexpected extra arguments: ${positional.slice(1).join(" ")}`);
  }
  options.input = positional[0];
  if (first === "compile" && (!options.out || options.out.length === 0)) {
    cliError(`compile requires --out <out.ir.json>.\n${usage()}`);
  }
  if (first === "generate" && (!options.out || options.out.length === 0)) {
    cliError(`generate requires --out <directory>.\n${usage()}`);
  }
  if (first === "generate" && options.testOut !== undefined && options.testOut.length === 0) {
    cliError("--test-out requires a non-empty directory.");
  }
  if (first === "generate" && options.swiftModule !== undefined && options.swiftModule.length === 0) {
    cliError("--swift-module requires a non-empty module name.");
  }
  if (first === "generate" && options.target !== "swift") {
    cliError('generate currently requires --target swift.');
  }
  if (first !== "generate" && (options.target !== undefined || options.testOut !== undefined || options.swiftModule !== undefined || options.allowUncovered === true)) {
    cliError("--target, --test-out, --swift-module, and --allow-uncovered can only be used with generate.");
  }
  if (first === "generate" && options.testOut !== undefined && options.swiftModule === undefined) {
    cliError("Swift MBT test generation with --test-out requires --swift-module <module>.");
  }
  if (first === "generate" && options.testOut === undefined && options.swiftModule !== undefined) {
    cliError("--swift-module requires --test-out <test-directory>.");
  }
  if (first === "generate" && options.testOut === undefined && options.allowUncovered === true) {
    cliError("--allow-uncovered requires --test-out <test-directory>.");
  }
  return { command: first, options };
}

function serializeIr(ir: IrDocument): string {
  return `${JSON.stringify(ir, null, 2)}\n`;
}

function writeAtomic(filePath: string, content: string): void {
  const resolved = path.resolve(filePath);
  const dir = path.dirname(resolved);
  mkdirSync(dir, { recursive: true });
  const tempPath = path.join(
    dir,
    `.${path.basename(resolved)}.tmp-${process.pid}-${randomBytes(6).toString("hex")}`,
  );
  try {
    writeFileSync(tempPath, content, { encoding: "utf8", mode: 0o644 });
    renameSync(tempPath, resolved);
  } catch (error) {
    try {
      rmSync(tempPath, { force: true });
    } catch {
      // Best-effort temp cleanup.
    }
    throw error;
  }
}

function main(): number {
  try {
    const parsed = parseArgs(process.argv.slice(2));
    if (parsed.command === "version") {
      process.stdout.write(`${GENERATOR_VERSION}\n`);
      return 0;
    }
    if (parsed.command === "help") {
      process.stdout.write(`${usage()}\n`);
      return 0;
    }
    const input = parsed.options.input!;
    const options = {
      main: parsed.options.main,
      init: parsed.options.init,
      step: parsed.options.step,
    };
    if (parsed.command === "compile") {
      const ir = compileQuintFile(input, options);
      writeAtomic(parsed.options.out!, serializeIr(ir));
      return 0;
    }
    if (parsed.command === "generate") {
      const ir = compileQuintFile(input, options);
      const generated = generateSwiftFiles(ir, {
        swiftModule: parsed.options.swiftModule,
        allowUncovered: parsed.options.allowUncovered,
      });
      writeAtomic(path.join(parsed.options.out!, generated.sourceFileName), generated.source);
      if (parsed.options.testOut !== undefined) {
        writeAtomic(path.join(parsed.options.testOut, generated.testFileName), generated.test);
      }
      return 0;
    }
    checkQuintFile(input, options);
    return 0;
  } catch (error) {
    if (error instanceof CompileError) {
      process.stderr.write(`${formatDiagnostics(error.diagnostics)}\n`);
      return 1;
    }
    const message = error instanceof Error ? error.message : String(error);
    process.stderr.write(`error[E_CLI_FAILED]: ${message}\n`);
    return 1;
  }
}

process.exitCode = main();
