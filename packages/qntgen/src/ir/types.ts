export const IR_VERSION = "0.2" as const;
export const GENERATOR_VERSION = "0.2.0" as const;

export type IrType =
  | { kind: "int" }
  | { kind: "bool" }
  | { kind: "str" }
  | { kind: "unit" }
  | { kind: "typeRef"; id: string };

export interface IrTypeField {
  name: string;
  type: IrType;
}

export interface IrVariantCase {
  tag: string;
  payload: IrType;
}

export type IrNamedType =
  | {
      kind: "record";
      id: string;
      name: string;
      fields: IrTypeField[];
    }
  | {
      kind: "variant";
      id: string;
      name: string;
      cases: IrVariantCase[];
    };

export interface IrParameter {
  id: string;
  name: string;
  type: IrType;
}

export type IrExpression =
  | { kind: "integer"; type: IrType; value: string }
  | { kind: "boolean"; type: IrType; value: boolean }
  | { kind: "string"; type: IrType; value: string }
  | { kind: "unit"; type: IrType }
  | { kind: "stateRef"; type: IrType; id: string }
  | { kind: "paramRef"; type: IrType; id: string }
  | { kind: "localRef"; type: IrType; id: string }
  | { kind: "defRef"; type: IrType; id: string }
  | { kind: "unary"; type: IrType; op: "neg" | "not"; operand: IrExpression }
  | {
      kind: "binary";
      type: IrType;
      op:
        | "add"
        | "sub"
        | "mul"
        | "div"
        | "mod"
        | "pow"
        | "eq"
        | "neq"
        | "lt"
        | "lte"
        | "gt"
        | "gte"
        | "and"
        | "or"
        | "implies"
        | "iff";
      left: IrExpression;
      right: IrExpression;
    }
  | {
      kind: "if";
      type: IrType;
      condition: IrExpression;
      then: IrExpression;
      else: IrExpression;
    }
  | {
      kind: "let";
      type: IrType;
      id: string;
      value: IrExpression;
      body: IrExpression;
    }
  | {
      kind: "call";
      type: IrType;
      definitionId: string;
      arguments: IrExpression[];
    }
  | {
      kind: "record";
      type: IrType;
      fields: Array<{ name: string; value: IrExpression }>;
    }
  | {
      kind: "field";
      type: IrType;
      record: IrExpression;
      name: string;
    }
  | {
      kind: "variant";
      type: IrType;
      tag: string;
      payload: IrExpression;
    }
  | {
      kind: "matchVariant";
      type: IrType;
      scrutinee: IrExpression;
      cases: IrMatchCase[];
    };

export interface IrMatchCase {
  tag: string;
  binding?: string;
  body: IrExpression;
}

export type IrDefinition =
  | {
      kind: "val";
      id: string;
      name: string;
      type: IrType;
      value: IrExpression;
    }
  | {
      kind: "def";
      id: string;
      name: string;
      parameters: IrParameter[];
      returnType: IrType;
      body: IrExpression;
    };

export interface IrStateField {
  id: string;
  name: string;
  type: IrType;
  traceKey: string;
}

export interface IrAssignment {
  fieldId: string;
  value: IrExpression;
}

export interface IrTraceInput {
  parameterId: string;
  nondetKey: string;
}

export interface IrAction {
  id: string;
  name: string;
  parameters: IrParameter[];
  guard: IrExpression;
  updates: IrAssignment[];
  trace: {
    actionName: string;
    inputs: IrTraceInput[];
  };
}

export interface IrDocument {
  irVersion: typeof IR_VERSION;
  module: string;
  source: {
    quintVersion: string;
    generatorVersion: string;
    fingerprint: string;
    mainFile: string;
  };
  types: IrNamedType[];
  definitions: IrDefinition[];
  state: IrStateField[];
  initial: IrAssignment[];
  actions: IrAction[];
}
