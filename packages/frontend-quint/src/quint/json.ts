import jsonBigIntFactory from "json-bigint";
import { CompileError, makeDiagnostic } from "../diagnostics.js";

export interface JsonParseContext {
  file?: string;
  module?: string;
}

function invalidJson(message: string, context: JsonParseContext): never {
  throw new CompileError(
    makeDiagnostic("E_INVALID_JSON", message, {
      file: context.file,
      module: context.module,
    }),
  );
}

/**
 * Strict JSON scanner that rejects duplicate object keys at every nesting level.
 * Also validates JSON syntax so that duplicate-key detection cannot be bypassed
 * by malformed input. Returns the decoded JSON text for a given context.
 */
export function assertNoDuplicateJsonKeys(
  text: string,
  context: JsonParseContext = {},
): void {
  let index = 0;
  const length = text.length;

  const fail = (message: string): never =>
    invalidJson(`${message} at character ${index}`, context);

  const skipWhitespace = (): void => {
    while (index < length) {
      const ch = text[index];
      if (ch === " " || ch === "\t" || ch === "\n" || ch === "\r") {
        index += 1;
      } else {
        break;
      }
    }
  };

  const parseString = (): string => {
    if (text[index] !== '"') fail("Expected string");
    const start = index;
    index += 1;
    while (index < length) {
      const ch = text[index];
      if (ch === '"') {
        index += 1;
        const raw = text.slice(start, index);
        try {
          return JSON.parse(raw) as string;
        } catch {
          return fail("Invalid string literal");
        }
      }
      if (ch === "\\") {
        index += 1;
        if (index >= length) fail("Unterminated escape sequence");
        const esc = text[index];
        if (esc === "u") {
          for (let i = 0; i < 4; i += 1) {
            index += 1;
            if (index >= length || !/[0-9a-fA-F]/.test(text[index] ?? "")) {
              fail("Invalid unicode escape");
            }
          }
          index += 1;
        } else if (
          esc === '"' ||
          esc === "\\" ||
          esc === "/" ||
          esc === "b" ||
          esc === "f" ||
          esc === "n" ||
          esc === "r" ||
          esc === "t"
        ) {
          index += 1;
        } else {
          fail("Invalid escape sequence");
        }
      } else {
        const code = ch!.charCodeAt(0);
        if (code < 0x20) fail("Unescaped control character in string");
        index += 1;
      }
    }
    return fail("Unterminated string literal");
  };

  const parseNumber = (): void => {
    const slice = text.slice(index);
    const match = /^-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?/.exec(slice);
    if (!match) fail("Invalid number literal");
    index += match![0].length;
  };

  const parseValue = (path: string): void => {
    skipWhitespace();
    if (index >= length) fail("Unexpected end of JSON input");
    const ch = text[index];
    if (ch === "{") {
      index += 1;
      skipWhitespace();
      const keys = new Set<string>();
      if (text[index] === "}") {
        index += 1;
        return;
      }
      while (true) {
        skipWhitespace();
        const key = parseString();
        if (keys.has(key)) {
          throw new CompileError(
            makeDiagnostic(
              "E_DUPLICATE_KEY",
              `Duplicate JSON object key "${key}" at ${path}`,
              {
                file: context.file,
                module: context.module,
                path: `${path}.${key}`,
              },
            ),
          );
        }
        keys.add(key);
        skipWhitespace();
        if (text[index] !== ":") fail("Expected ':' after object key");
        index += 1;
        parseValue(`${path}.${key}`);
        skipWhitespace();
        const sep = text[index];
        if (sep === ",") {
          index += 1;
          skipWhitespace();
          continue;
        }
        if (sep === "}") {
          index += 1;
          return;
        }
        fail("Expected ',' or '}' in object");
      }
    }
    if (ch === "[") {
      index += 1;
      skipWhitespace();
      if (text[index] === "]") {
        index += 1;
        return;
      }
      let item = 0;
      while (true) {
        parseValue(`${path}[${item}]`);
        item += 1;
        skipWhitespace();
        const sep = text[index];
        if (sep === ",") {
          index += 1;
          continue;
        }
        if (sep === "]") {
          index += 1;
          return;
        }
        fail("Expected ',' or ']' in array");
      }
    }
    if (ch === '"') {
      parseString();
      return;
    }
    if (ch === "t") {
      if (text.slice(index, index + 4) !== "true") fail("Invalid literal");
      index += 4;
      return;
    }
    if (ch === "f") {
      if (text.slice(index, index + 5) !== "false") fail("Invalid literal");
      index += 5;
      return;
    }
    if (ch === "n") {
      if (text.slice(index, index + 4) !== "null") fail("Invalid literal");
      index += 4;
      return;
    }
    if (ch === "-" || (ch !== undefined && ch >= "0" && ch <= "9")) {
      parseNumber();
      return;
    }
    fail(`Unexpected character ${JSON.stringify(ch)}`);
  };

  skipWhitespace();
  parseValue("$");
  skipWhitespace();
  if (index !== length) fail("Unexpected trailing characters after JSON value");
}

const bigIntJsonParser = jsonBigIntFactory({
  useNativeBigInt: true,
  alwaysParseAsBig: true,
});

/**
 * Parse JSON without passing numbers through IEEE-754 doubles.
 * Every JSON number is represented as a native bigint.
 */
export function parseJsonLossless(text: string, context: JsonParseContext = {}): unknown {
  assertNoDuplicateJsonKeys(text, context);
  try {
    return bigIntJsonParser.parse(text) as unknown;
  } catch (error) {
    const detail = error instanceof Error ? error.message : String(error);
    throw new CompileError(
      makeDiagnostic("E_INVALID_JSON", `Unable to parse JSON: ${detail}`, {
        file: context.file,
        module: context.module,
      }),
    );
  }
}

/**
 * Parse JSON with duplicate-key rejection using standard JSON semantics.
 * Used for Portable Model IR documents, which do not contain unquoted integers.
 */
export function parseJsonStrict(text: string, context: JsonParseContext = {}): unknown {
  assertNoDuplicateJsonKeys(text, context);
  try {
    return JSON.parse(text) as unknown;
  } catch (error) {
    const detail = error instanceof Error ? error.message : String(error);
    throw new CompileError(
      makeDiagnostic("E_INVALID_JSON", `Unable to parse JSON: ${detail}`, {
        file: context.file,
        module: context.module,
      }),
    );
  }
}
