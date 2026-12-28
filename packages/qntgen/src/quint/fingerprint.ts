import { createHash } from "node:crypto";
import { IR_VERSION } from "../ir/types.js";

export interface FingerprintInput {
  irVersion?: string;
  quintVersion: string;
  generatorVersion: string;
  module: string;
  mainFile: string;
  init: string;
  step: string;
  files: Array<{ path: string; bytes: Buffer | string }>;
}

/**
 * Compute the Portable Model IR 0.1 reproducible provenance fingerprint.
 * Each component is prefixed by its unpadded decimal UTF-8 byte length and ':'.
 */
export function computeFingerprint(input: FingerprintInput): string {
  const hash = createHash("sha256");
  const addComponent = (value: string | Buffer): void => {
    const bytes = typeof value === "string" ? Buffer.from(value, "utf8") : value;
    hash.update(Buffer.from(`${bytes.length}:`, "ascii"));
    hash.update(bytes);
  };

  addComponent(input.irVersion ?? IR_VERSION);
  addComponent(input.quintVersion);
  addComponent(input.generatorVersion);
  addComponent(input.module);
  addComponent(input.mainFile);
  addComponent(input.init);
  addComponent(input.step);

  const files = [...input.files].sort((a, b) =>
    Buffer.compare(Buffer.from(a.path, "utf8"), Buffer.from(b.path, "utf8")),
  );
  for (const file of files) {
    addComponent(file.path);
    addComponent(file.bytes);
  }
  return hash.digest("hex");
}
