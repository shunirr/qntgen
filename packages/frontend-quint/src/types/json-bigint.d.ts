declare module "json-bigint" {
  interface JsonBigIntOptions {
    strict?: boolean;
    storeAsString?: boolean;
    alwaysParseAsBig?: boolean;
    useNativeBigInt?: boolean;
    protoAction?: "error" | "ignore" | "preserve";
    constructorAction?: "error" | "ignore" | "preserve";
  }

  interface JsonBigIntParser {
    parse(text: string): unknown;
    stringify(value: unknown): string;
  }

  function jsonBigIntFactory(options?: JsonBigIntOptions): JsonBigIntParser;

  export default jsonBigIntFactory;
}
