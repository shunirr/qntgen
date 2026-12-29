# Quint Codegen — 設計・実装計画

- 作成日: 2026-12-28
- ステータス: v0.1.0 に向けた実装前の設計を記録。現在の実装仕様は `usage.md` と `architecture.md` を参照。
- 対象読者: Coding Agent（Orca 等）および開発者
- プロジェクト名・パッケージ名は仮称。公開前に名前、ライセンス、公開権限を確認する。

## 1. 背景、目的、開発体験

既存のアプリケーション開発では、画面・機能の状態管理を I/O から切り離し、状態とイベントから次の状態を決定する純粋なステートマシンとして記述できる。Quint でその仕様と不変条件をモデル化し、Quint のトレースを Dart 実装に適用する Model-Based Testing（MBT）で振る舞いを比較できる。

現状では Quint と Dart を別々に維持する必要がある。AI を介した変換は便利だが、コードとテストの同期、変換結果のレビューが各機能の開発者に求められる。

**Quint を実行可能なドメインロジックの Single Source of Truth とする決定的なコード生成ツールチェーンを、独立した OSS として開発する。** Quint の実行可能なサブセットを言語非依存の IR に変換し、ターゲット言語の実装コード、型、テストハーネスを生成する。最初のターゲットは Dart。Portable Model IR を共通契約として保ち、Swift target も追加する。

Protocol Buffers のような開発体験を、データ構造ではなく状態・振る舞いの定義に適用するイメージ。

### 1.1 要件

- 同一の仕様、設定、固定されたツールチェーンから同一の生成物を出力する。
- 日常のコード生成には LLM、AI API、意味の推測を一切必要としない。
- 生成物は手編集不要であり、アプリケーションから通常の Dart ライブラリとして使える。
- 未対応・非実行可能・曖昧な構文は診断とともに拒否し、黙って異なる動作を生成しない。
- 期待値には元の Quint が生成する ITF トレースを独立したオラクルとして使用する。
- 仕様固有のイベント dispatch、snapshot adapter、テストハーネスも生成する。
- CI で再生成・モデルの検査・MBT を実行できる。
- 通常の仕様変更 PR のレビュー対象を主として .qnt、不変条件、アプリ接続部分に絞る。コンパイラの変更は別途レビューする。

### 1.2 非目標

- 任意の Quint/TLA+ の完全なトランスパイル。
- 形式的に証明されたコンパイラ、または有限 MBT による全入力・全実行の等価性保証。
- Quint のパーサー、型検査器、Effect Analysis、モデルチェッカーの再実装。
- UI、ネットワーク、永続化、購読、スケジューラ、アプリケーション全体の生成。
- ソースコードから Quint への逆変換、任意の並行動作、検証専用の時間的性質の実装。
- v0.1.0 で複数言語バックエンドを完成させること。

## 2. アーキテクチャ

```mermaid
flowchart TD
    Q["Original Quint (.qnt)"] --> FC["Official Quint CLI"]
    FC --> QIR["Quint typed JSON IR"]
    QIR --> FE["TypeScript: validation and lowering"]
    FE --> IR["Portable Model IR (.json)"]
    IR --> B["Dart code generator"]
    B --> D["Generated Dart"]
    B --> H["Generated MBT harness"]
    IR --> SW["Swift backend"]
    SW --> SD["Generated Swift build output"]
    SW --> ST["Generated XCTest replay"]
    Q --> S["Official Quint simulator"]
    S --> T["ITF traces and MBT metadata"]
    T --> M["Generic Dart MBT runtime"]
    D --> M
    H --> M
    T --> ST
    SD --> ST
    M --> R["Conformance report"]
    D --> A["Application"]
    Q --> V["Quint model checking"]
    IR -. future .-> X["TypeScript / Kotlin backends"]
```

生成経路とオラクル経路を分離する。期待値を独自 IR のインタプリタや生成 Dart/Swift の遷移規則から生成してはならない。誤った変換を同じ誤った規則でテストすることになるためである。

### 2.1 パッケージ境界

Monorepo で開発し、npm と pub.dev に独立したパッケージとして配布する。

| 仮称 | 言語・配布先 | 責務 |
|---|---|---|
| qntgen frontend / Swift backend | TypeScript / npm + SwiftPM plugin | CLI、公式 Quint 呼び出し、サブセット検証、IR lowering、ビルド時のアプリ target 用 Swift + XCTest source 生成 |
| Portable IR | JSON Schema + Markdown / GitHub、必要なら npm に同梱 | 言語非依存の公開契約、実行意味論、バージョン管理、fixtures |
| quint_codegen | Dart / pub.dev | IR から Dart コードおよび MBT ハーネスの生成 |
| quint_mbt | Dart / pub.dev | ITF 読み込み、トレース再生、状態比較、レポート |
| quint_runtime（必要な場合のみ） | Dart / pub.dev | 生成実装のための最小の共通 runtime |

プロダクション Dart コードは Node.js、Quint CLI、モデルチェッカー、テストパッケージに依存しない。Swift は SwiftPM/Xcode build plugin から開発時の qntgen CLI を呼び、生成物をビルド出力に置く。`.qnt` が唯一の手書きモデルソースとなり、生成 Swift はソース管理に含めない。生成 Swift はアプリ target に、生成 XCTest は test target に入り、実行時には Node.js と Quint CLI に依存しない。両 target は任意精度整数の BigInt package に依存する。

### 2.2 推奨リポジトリ構成

```text
quint-codegen/
  README.md
  LICENSE
  AGENTS.md
  CHANGELOG.md
  package.json
  pnpm-workspace.yaml
  pnpm-lock.yaml
  ir/
    schema.json
    SEMANTICS.md
    VERSIONING.md
    examples/
  packages/
    frontend-quint/
      package.json
      src/
        cli/
        quint/
        lower/
        validation/
        ir/
        diagnostics/
      test/
    quint_codegen/
      pubspec.yaml
      bin/generate.dart
      lib/
      test/
    quint_mbt/
      pubspec.yaml
      lib/
      test/
  examples/
    counter/
    turnstile/
    swap/
    async_request/
  tests/
    fixtures/
      positive/
      negative/
    conformance/
    mutation/
  docs/
    supported-subset.md
    usage.md
    architecture.md
    release.md
  scripts/
  .github/workflows/
```

既存リポジトリの構成、AGENTS.md、ロックファイルがある場合は優先する。Node の package manager は pnpm を第一候補とする。Dart workspace は必要以上に追加管理ツールを導入しない。

## 3. TypeScript フロントエンド

### 3.1 公式 Quint の再利用

公式 CLI には構文解析、名前解決、型検査、モジュール展開を含む JSON ターゲットがある。

```sh
quint compile --target=json --main counter --out=counter.quint-ir.json counter.qnt
```

初期版は公式 CLI を子プロセスとして使う。シェル文字列連結を避け、引数配列で起動し、終了コードと diagnostics を検査。--out で一時ファイルに書き出した JSON を読む。

着手時に実際の Quint CLI、compile JSON の shape、トレースの shape を確認してバージョンを固定する。生成器と MBT は同じバージョンを使用する。

Quint の JSON IR は安定した公開 ABI であることを前提にしない。バージョン固有の adapter を frontend 内に閉じ込める。公式の公開 API が利用可能であると確認できた場合のみ in-process 呼び出しを検討する。参考: https://github.com/quint-co/quint/issues/2071 。

### 3.2 変換パイプライン

1. CLI 実行、入力・依存モジュール解決、型・Effect 情報取得。
2. コンパイル対象 module、init、step、action を決定。名前の解決は公式 IR の ID などを使う。
3. サブセット検査。実行不能な action、未対応型/operator、曖昧なイベント対応を拒否。
4. 状態、型、純粋関数、式、初期状態、ガード、同時状態更新を独自 IR へ正規化。
5. MBT で使用する state key、action name、nondet binding と IR ID の対応を構築。
6. JSON Schema と意味論上の制約 (semantic validator) を検証。
7. source fingerprint、IR version、Quint version、generator version を出力。

Schema 検査だけでは、型整合性、参照解決、一意な更新、網羅性を保証できない。semantic validator を独立させる。

### 3.3 診断

- エラーには source file、module、definition 原名、可能なら source span とエラーコードを含める。不明な位置は捏造せず、判明した情報を提示する。
- unknown operator/type、曖昧な nondet、複数の更新、未知の IR version、出力識別子の衝突を拒否する。
- 未対応の式を TODO、null、常に true、空メソッドなどで代用しない。
- 実装対象の依存に未対応構文が含まれる場合も失敗。検証専用プロパティは実装生成対象外と明示する。
- 全検証と生成完了後にファイルを置き換える。失敗時に部分的な生成物を残さず、過去の生成物が残る場合は明示する。

### 3.4 CLI（提案）

```sh
quint-codegen compile specs/counter.qnt --main counter --out build/counter.ir.json
quint-codegen check specs/counter.qnt --main counter
quint-codegen --version
```

check は型検査・サブセット検査であり、Quint の verify と区別する。TypeScript の programmatic API と CLI は共通の compile 処理を利用する。

## 4. 対応する Quint サブセット

### 4.1 最初のスコープ

| 機能 | MVP | 追加候補 |
|---|---|---|
| Types | int, bool, str | Record, Tuple, Variant, List, Set, Map |
| Variables | global var、複数フィールド | 複数 module instance |
| Init | 固定・一意の初期化 | parameterized init |
| Expressions | literals, refs, eq/neq, bool, +, -, *, 比較, if/else, let | 高階演算、多相、除算・剰余、コレクション演算 |
| Pure defs | 型付き引数・非再帰の呼び出し | 複雑な関数・再帰 |
| Actions | named action, guard, 同時代入, 明示的な unchanged | 複雑な合成、条件分岐付き更新 |
| any | step における named action 選択 | ネストした非決定的分岐 |
| nondet | MBT wrapper 内の finite input を event parameter に対応 | 非決定的な内部更新 |
| Invariants / temporal | 元の Quint で検査。実装の生成対象外 | 対応可能な純粋な state predicate の生成 |

README には fixture が実際に通った機能だけを対応済みと記載する。Record/Variant は状態・イベントの表現として重要なので scalar の次に優先する。コレクションの全面対応を急がない。

### 4.2 遷移の実行意味論

- 現在の状態 S とイベント E に対して guard が成立する場合だけ action を適用する。
- guard false は Rejected、valid な no-op は Applied(sameState) とする。両者は異なる。
- すべての更新 RHS は同一の更新前の S と E で評価し、その結果から S' を一度に作る。Quint の同時代入を逐次代入に変換しない。
- 全 state variables の次状態が一意に定まる必要がある。変更なしは明示された identity update 等から導く。未記述を勝手に unchanged としない。
- init は全変数を一意に初期化する。非決定的初期化は当初拒否。
- S と E から複数の次状態があり得る場合は拒否。非決定性が外部入力として明示されれば対応可能。
- 未定義演算、短絡評価、分岐の評価順は公式 Quint と意味論を照合できる範囲のみ対応。

### 4.3 Machine と検証環境の分離

```text
spec/
  machine.qnt      # state, pure definitions, executable actions
  environment.qnt  # finite inputs, nondet choices, MBT wrappers
  properties.qnt   # invariants and temporal properties
```

初期版は単一 module 内の命名・設定規約でもよい。machine のコンパイル対象と simulation の対象を設定で区別する。

モデル検査用の finite input domain は production input constraint と同義ではない。例えば検証で 1〜3 の数を生成しても実行時に 4 以上が正当なことはある。実行時の制約は明示的な guard にする。

MBT input を action name と nondet metadata から一意に復元できない場合は、明示マッピングを要求するか拒否する。入れ子の any、無名 action、重複した nondet 名等を安易にサポートしない。

### 4.4 最初のサンプル

以下は原案。固定バージョンの Quint で typecheck / simulate / compile してから fixture とする。

```quint
module counter {
  var count: int

  action init = count' = 0
  action increment = count' = count + 1
  action reset = count' = 0

  action step = any {
    increment,
    reset
  }

  invariant nonnegative = count >= 0
}
```

追加 fixture:
- turnstile : locked/unlocked、無効イベントと no-op の違い。
- swap : 2 field の同時代入。
- parameterized counter : finite nondet input → event parameter。
- async_request : 独立した一般的なリクエスト世代管理。古い入力を破棄する正常・異常系。
- Record/Variant : 対応拡張時の test fixture。

## 5. Portable Model IR

### 5.1 設計原則

Quint の内部 AST を直接公開契約にせず、実行可能なサブセットを明示的なデータ構造・意味論で表現する。状態、イベント、純粋関数、型、式、ガード、アトミックな状態更新を扱う。

- JSON discriminated union を用いる。kind は規定された列挙値。各 node の形状と静的な型を定義する。
- 参照用 ID と表示/生成用 name を分ける。ターゲットの reserved words は backend の責務。
- stateRef, paramRef, localRef を区別する。純粋関数呼び出しは definition ID を参照。
- 生のソース片、任意の eval、ターゲット言語の構文を IR に入れない。
- 更新は AST の逐次命令ではなく、更新前 snapshot から新しい値を計算する式の集合とする。
- unknown feature は拒否し、できる範囲に黙って縮退しない。
- source origin が必要な場合、安定した相対ファイルパスと定義名を用いる。

### 5.2 IR の構造

| 名前 | 役割 |
|---|---|
| irVersion | IR schema と意味論のバージョン |
| module | 対象モジュール |
| source | Quint version, generator version, fingerprint |
| types | named Record / Variant 等の型定義 |
| definitions | pure function / val definitions |
| state | ID、名前、型、ITF での元の state key のリスト |
| initial | state field ID ごとの初期値式 |
| actions | ID、名前、parameters、guard、updates、trace binding |
| trace binding | actionTaken 名と nondetPicks key → parameter ID の対応 |

式の種類は integer/boolean/string literal、stateRef/paramRef/localRef、unary/binary operator、if、let、call などから開始する。実装時に厳密な TypeScript discriminated union と JSON Schema を作る。各 kind の required field、値域、型制約を明示し、未知の kind/field を拒否する。

### 5.3 JSON 例（counter の increment 部分の抜粋）

```json
{
  "irVersion": "0.1",
  "module": "counter",
  "source": {
    "quintVersion": "<pinned>",
    "generatorVersion": "0.1.0",
    "fingerprint": "<sha256>"
  },
  "types": [],
  "definitions": [],
  "state": [
    {
      "id": "count",
      "name": "count",
      "type": {"kind": "int"},
      "traceKey": "count"
    }
  ],
  "initial": [
    {
      "fieldId": "count",
      "value": {
        "kind": "integer",
        "type": {"kind": "int"},
        "value": "0"
      }
    }
  ],
  "actions": [
    {
      "id": "increment",
      "name": "increment",
      "parameters": [],
      "guard": {
        "kind": "boolean",
        "type": {"kind": "bool"},
        "value": true
      },
      "updates": [
        {
          "fieldId": "count",
          "value": {
            "kind": "binary",
            "type": {"kind": "int"},
            "op": "add",
            "left": {
              "kind": "stateRef",
              "type": {"kind": "int"},
              "id": "count"
            },
            "right": {
              "kind": "integer",
              "type": {"kind": "int"},
              "value": "1"
            }
          }
        }
      ],
      "trace": {
        "actionName": "increment",
        "inputs": []
      }
    }
  ]
}
```

これは IR の設計例。実際の counter は reset も含む。version/hash のプレースホルダは本物の生成物へ出力しない。

引数は `{id, name, type}`、trace.inputs は `{parameterId, nondetKey}` の配列とする。field や action の参照は ID を使用する。trace metadata の原名を生成された Dart 識別子から逆算しない。

### 5.4 値・型の意味論

| 対象 | 方針 |
|---|---|
| Integer | 数学的整数。IR integer literal は正規化された十進文字列、Dart は BigInt を原則とする。 |
| Bool | 暗黙の truthy/falsy 変換をしない。 |
| String | 初期版はリテラル・等価比較等。Unicode の長さや index は意味論を照合するまで未対応。 |
| Record | フィールド名と構造的等価性。immutable value。 |
| Tuple | 固定アリティ、位置による等価性。 |
| List | 順序・重複を保持。immutable。 |
| Set | 順序によらず構造的に比較。 |
| Map | キーの構造的等価性、missing key の意味、順序の違いを定義。 |
| Variant | タグと payload。勝手に untagged null に置換しない。 |
| 除算・剰余 | 負値と 0 の semantics を Quint と照合できるまで未対応。 |
| State updates | RHS は同じ旧 snapshot を参照し、結果を一括適用。 |

JavaScript での公式 Quint JSON IR の decoding 時点でも整数精度を失わないこと。公式 JSON の整数表現を確認し、必要に応じ lossless JSON parser を使うか、精度保証できない入力を拒否する。丸めた後に BigInt を使っても正しくならない。

Dart の通常の int を利用したい場合は bounded-int profile として後日追加を検討する。VM/Web の数値範囲・overflow を明記し、暗黙に変換しない。

Collection 等の後続 feature は、Quint の equality と undefined behavior、Dart の hash/equality/immutability を確認してから対応を宣言する。

### 5.5 バージョン・決定性

- JSON Schema と SEMANTICS.md が公開契約。IR version は package version と独立。
- 破壊的変更時は IR version を上げ、backend は未知の version/features を拒否。
- 配列や object property の出力順を固定し、絶対パス・timestamp・乱数・環境依存の改行を出力に含めない。
- fingerprint は .qnt の内容、全依存モジュール・設定・Quint version・IR/generator version に基づく。ハッシュ方式と canonicalization を文書化。
- 依存閉包が完全に解決できない間は、単一ファイルだけをサポートするなど制限する。import の変更を見逃すハッシュを正式仕様にしない。
- 生成コードのヘッダには generator/version と IR fingerprint を記録。実行日時は記録しない。
- provenance は再現・変更検出のための情報であり、変換の正しさの証明ではない。

## 6. Dart バックエンド

### 6.1 生成するもの

- immutable State
- typed Event（action の引数を型付け）
- deterministic initial state
- pure reducer `reduce(state, event)` と Applied(nextState) / Rejected
- structural equality と snapshot encoding のための API
- 対応する pure defs
- 仕様固有の MBT adapter と generated test

Dart stable SDK を利用する。Flutter や特定の state management framework は必須依存にしない。code_builder と dart_style を候補とする。テンプレートを用いる場合も、名前解決、escaping、演算子の優先順位を検証する。

### 6.2 Dart 出力例

```dart
// GENERATED CODE - DO NOT MODIFY BY HAND.

final class CounterState {
  const CounterState({required this.count});
  final BigInt count;
}

sealed class CounterEvent {
  const CounterEvent();
}

final class Increment extends CounterEvent {
  const Increment();
}

final class Reset extends CounterEvent {
  const Reset();
}

sealed class CounterTransition {
  const CounterTransition();
}

final class Applied extends CounterTransition {
  const Applied(this.state);
  final CounterState state;
}

final class Rejected extends CounterTransition {
  const Rejected();
}

final class CounterMachine {
  const CounterMachine();

  CounterState initial() => CounterState(count: BigInt.zero);

  CounterTransition reduce(CounterState state, CounterEvent event) =>
      switch (event) {
        Increment() => Applied(
            CounterState(count: state.count + BigInt.one),
          ),
        Reset() => Applied(CounterState(count: BigInt.zero)),
      };
}
```

API を説明する簡略例。実際の出力には State の構造的等価性と snapshot 読み出しを生成する。複数の state field は RHS を全て旧 state で評価し、新しい State を構築する。

final field だけでは deep immutability を保証できない。可変 collection 対応時は defensive copy 等で変更不能な値と構造的等価性を提供する。

Dart reserved word、識別子の変換・衝突を決定的に解決（もしくはエラー）。state/trace key と生成名は分離する。

### 6.3 副作用の境界と将来拡張

アプリが State を保持し、イベントを渡し、新しい状態を UI 等に反映する。通信・購読・永続化・タイマー自体は手書きの既存 code に残す。

将来的には以下を扱う。

```text
reduce(State, Event) -> Applied(NextState, Commands) | Rejected
```

Command は副作用の実行判断であり、実際の I/O 実行ではない。v0.1 は必須機能にしない。拡張時は順序、消費、観測の意味論を仕様化し、Quint の独立トレースでも出力を観測できる設計にする。モデルで抽象化して失われたプロダクション情報を生成器が推測して補わない。

## 7. MBT runtime / テストハーネス

### 7.1 公式 Quint をオラクルにする

```sh
mkdir -p build/traces
quint run specs/counter.qnt --main counter --mbt \
  --seed=0x42 --max-steps=30 --n-traces=100 \
  --out-itf=build/traces/counter_{seq}.itf.json
```

実際の CLI の挙動は固定した Quint で確認する。公式 docs で --mbt は experimental。mbt::actionTaken と mbt::nondetPicks が得られるが、ネストした any 等で値の帰属が変わり得る。初期状態、action 名、入力の記録方法を公式 trace fixture により確認する。

ITF specification: https://apalache-mc.org/docs/adr/015adr-trace.html

### 7.2 汎用 runtime

quint_mbt の責務:

1. Trace directory を列挙し、ITF と MBT metadata を厳密に decode。
2. trace ごとに実装を独立初期化。期待初期状態と実装 snapshot を比較。
3. 各 step の actual action name と nondet picks から typed Event を作る。
4. 実装の reducer を呼ぶ。実装結果から snapshot を取得する。
5. 元の Quint のトレースの次状態と比較。次の step に進む。
6. mismatch なら trace/step/action/input/expected/actual/field diff/seed を報告。
7. 比較件数、実行件数、失敗件数、未到達 action を report。

仕様ごとのイベント生成と snapshot 変換は generator が生成する。

```dart
// API の概略。具体的な型名は実装で確定する。
abstract interface class ReplayDriver<S, E> {
  S initial();
  E decodeEvent(RecordedAction action);
  ReplayResult<S> apply(S previous, E event);
  Map<String, ItfValue> snapshot(S actual);
}
```

手書き実装向けにも同じ interface を提供する。

重要な制約:
- decodeEvent / apply に次状態の期待値を渡さない。
- ITF の expected state を production state に注入したり、それを actual snapshot として返したりしない。
- snapshot は実装から取得した値のみ使用する。
- state keys を厳密に検査する。ITF の trace metadata / MBT metadata は別扱い。全 field の比較を要求し、勝手に比較対象から外さない。
- projection を後日導入する場合は、観測対象を明示して report する。
- Expected value の decoding と equality は生成された遷移規則とは独立に実装・fixture test する。
- BigInt、set/map/record/list/variant 等の ITF tagged representation を仕様に従って正規化する。対応済み型のみ許容する。
- Quint が許した step で Rejected なら mismatch。未知 action、欠損 input、field 欠損、不明な値は fail。黙って skip しない。
- trace が 0 件、破損、全 step を実行できない場合は fail。初期状態だけの trace は比較するが、実行可能 action が 0 件の campaign を十分な conformance と扱わない。

### 7.3 Generated harness

Dart backend が以下を生成する。

```text
lib/generated/counter.g.dart
test/generated/counter.mbt.g.dart
test/generated/counter_mbt_test.dart
```

前者は production 用。後者は generated ReplayDriver と package:test から呼び出す汎用 runtime の entrypoint。ビジネスロジックの期待値をテスト側に生成しない。

例: failure report

```text
Conformance mismatch
  model: counter
  trace: counter_008.itf.json
  step: 7
  action: increment
  inputs: {}
  field: count
  expected: 8
  actual: 7
  seed: 0x42
```

### 7.4 MBT の限界

- 有限トレース一致は全入力・全実行の等価性やコンパイラの正しさの証明ではない。
- Quint が許したトレースのみを replay すると、本来 disabled なイベントを生成実装が受理する欠陥を見逃し得る。負例もテストする。
- 初期版は元の Quint で期待する guard false の動作を検証した独立 fixture を使い、実装の Rejected と比較する。将来は Quint 側で disabled candidate を生成する負例オラクルを追加する。lowering 自身で期待値を算出したものを独立検証と呼ばない。
- action/observation coverage を確認し、必須ケース未到達を検出する。ランダム trace 数だけを成功の基準にしない。
- 不変条件の妥当性と検証境界は引き続きレビュー対象。
- アプリの非同期実行順序、UI、外部 effect の実行は別途 integration tests とする。

### 7.5 既存 MBT runner の利用

quint-mbt-kit は CLI を wraps し、trace generation、seed rotation、regression 保存、shrinking、coverage を担当する候補。利用する場合も Dart 側の replay driver は必要。v0.1 は公式 Quint CLI と Dart replay のみで動く最小構成を先に実現し、後からこの orchestration を接続する。互換性・ライセンス・実動作は着手時に確認する。

## 8. 利用 CLI と integration

完成時の CLI 契約案。未実装のコマンドを既に利用可能なものとして README に記載しない。

```sh
# 1: Quint のモデル検査・シミュレーション。
# 例: 不変条件のランダム simulation。必要に応じ quint verify も行う。
quint run specs/counter.qnt --main counter --max-steps=30

# 2: TypeScript frontend で言語非依存 IR を生成。
npx quint-codegen compile specs/counter.qnt \
  --main counter --out build/counter.ir.json

# 3: Dart generator で production 実装 + テストハーネスを生成。
dart run quint_codegen:generate \
  --ir build/counter.ir.json \
  --out lib/generated \
  --test-out test/generated

# 4: 元の Quint から expected behavior を生成。
mkdir -p build/traces
quint run specs/counter.qnt --main counter --mbt \
  --seed=0x42 --max-steps=30 --n-traces=100 \
  --out-itf=build/traces/counter_{seq}.itf.json

# 5: 独立した expected behavior を generated Dart に replay。
QUINT_MBT_TRACE_DIR=build/traces dart test test/generated
```

上記は VM 上で動かす初期版の例。環境変数による trace path 指定は提案したインターフェース。未公開時は workspace の local package / path dependency を使用する。本番 CI では npx の latest を暗黙に取得せずバージョンを固定する。

README の Quickstart は実際のコマンドで動作確認する。1 コマンドで compile/generate/replay できる script も提供する。

build_runner integration は追加候補。Freezed / json_serializable に近い感覚で扱えることを目指すが、まず独立した CLI と API を完成させる。build_runner が Node/Quint を直接起動することは必須としない。

### 8.1 レビューと generated artifacts

- .qnt と設定のみを business logic の正本にする。
- IR / generated .dart をコミットするかは利用者の選択。いずれも手編集禁止。
- コミットする場合は CI で再生成して diff check。コミットしない場合は build 中の生成を確実に行う。
- Quint、IR、generator、runtime、formatter versions と lockfiles を固定する。
- 変換器更新時には生成差分を確認できるようにし、全 conformance suite を実行する。
- 未対応モデルは手書き Dart と MBT の運用を継続する。生成コードに手書き fallback を導入しない。

## 9. テスト戦略

| レイヤー | 検証対象 |
|---|---|
| Quint IR fixtures | 固定 Quint の compile JSON から IR への lowering |
| Schema / semantic validator | version、参照、型、初期化・更新の一意性 |
| Negative compilation | 未対応型・演算、非決定性、曖昧な action mapping、壊れた IR |
| Golden / deterministic | IR、Dart、harness の再生成。golden 更新はレビュー対象 |
| Dart compile | analyzer、formatter、型、識別子、atomic update |
| MBT runtime unit tests | 独立 ITF decode/equality、欠損・不正 trace、報告 |
| Conformance E2E | 元 .qnt → 独立 ITF と元 .qnt → IR → Dart の比較 |
| Negative controls | 意味的 mutation を検出。実際にテストが欠陥を捕まえることを検査 |
| Regression | 過去の反例、固定 seed、バージョン変更 |

最低限の negative controls: init mismatch、actual/expected mismatch、guard false と no-op、誤った dispatch、未知 action、欠損 input/state field、0 trace、malformed ITF、巨大整数、同時更新。Collection を導入する場合は構造的等価性・順序の違いを追加する。

Mutation はテスト用一時ディレクトリの生成物にのみ適用する。analyzer が落ちただけでは MBT で検出したとみなさない。例えば加算を減算に変更した型検査可能な mutant が replay mismatch となることを検査する。snapshot 比較が一部を省略する誤りも負例で検出する。

### 9.1 v0.1.0 release gate

- [ ] Quint version を固定し、examples の typecheck / run / compile が通る。
- [ ] counter / turnstile / swap / parameterized action / 小規模な async_request を独立 sample として実行できる。
- [ ] State/Event/Machine は生成コードを編集せず Dart から利用できる。Quint/Node/テスト依存は production 用コードに含まれない。
- [ ] 同じ入力・設定・toolchain versions から IR/Dart/harness を二度生成し完全一致する。
- [ ] 生成 Dart の dart analyze、dart format --set-exit-if-changed、dart test が成功する。
- [ ] 元仕様から生成した ITF の初期状態と各 step を replay し、対象 state variables を全て比較する。
- [ ] Rejected と valid no-op の違い、および state の同時更新を fixture で検査する。
- [ ] 未対応構文、不正 IR、未知 metadata を失敗として扱う。trace 0 件を成功としない。
- [ ] 必須 action の未到達を検出する。固定 seed と fixture を記録する。
- [ ] 生成ロジックの意味的 mutation が 1 件以上 MBT mismatch となる。比較対象 field の欠落も検出する。
- [ ] Quickstart、対応表、制約、IR schema と意味論、テスト方法、既知の限界、ライセンスを公開可能な状態にする。
- [ ] npm / pub.dev の packaging validation、dry-run を実行する。実際のレジストリ公開は開発者の明示的な承認を待つ。

拡張機能の採用は意味論と fixture を追加した時点で決定する。時間不足なら未対応と明示し、成功を装わない。

### 9.2 CI

- Node/Quint 固定バージョンの frontend test と schema test。
- Dart SDK の formatter/analyzer/runtime unit tests。
- examples 全件の IR/Dart/MBT 生成・diff check・固定 seed conformance。
- PR では missing binary、empty trace、coverage insufficient を成功としない。
- 外部 solver を要するモデル検査を別ジョブにし、境界・timeout・利用可能な環境を明記する。
- CI の追加機能として nightly seed rotation、長い trace、過去に保存した regression を検討する。

## 10. 開発順序（Orca 向け作業指示）

最初から汎用コンパイラの全構造を作るのではなく、まず小さな Quint モデルから Dart とハーネスを生成し、Quint 自身の独立 trace でテストする vertical slice を完成させる。

### Phase 0: 環境と公式契約の確認

- リポジトリ、AGENTS.md、Node/Dart/Quint 環境を確認する。
- Quint のバージョンを固定し、counter の compile JSON と run --mbt の ITF を実際に生成・確認する。
- 公式の CLI option、整数表現、actionTaken/nondetPicks と state keys、初期状態・step の帰属を検査する。
- パッケージ名、候補ライブラリの利用可能性・ライセンスを確認する。架空 API で進めない。

**完了条件:** 生の JSON/ITF fixtures と再現コマンドが記録されている。

### Phase 1: TypeScript frontend + IR

- JSON Schema と semantics の必要最小限を定義。
- 公式 CLI を呼び出す adapter と validator。
- counter/swap を lowering。negative fixtures で未対応を拒否。

**完了条件:** counter.ir.json を決定的に生成し、schema と semantic validation が成功する。

### Phase 2: Dart backend

- Dart package と generator CLI、production state/event/reducer と test adapter。
- BigInt、guard、immutable state、atomic update、名前衝突を検査する。

**完了条件:** 生成コードが analyze/format/unit test に通り、そのまま外部コードから呼べる。

### Phase 3: MBT runtime / E2E

- 独立した ITF decoder と generic replay runtime。
- 生成ハーネスを用いて元 Quint の trace を replay。
- 初期化・状態比較・失敗報告・malformed/empty input。mutation で検出確認。

**完了条件:** counter の生成から MBT まで 1 script で実行成功。意味の変わる mutant で失敗。

### Phase 4: Useful subset / Examples

- turnstile、swap、parameterized action、async_request。
- pure defs、let/condition、複数 field、named nondet binding を必要な範囲で追加。
- Record/Variant を次の優先度とする。不完全な機能は未対応のままとする。
- 実際に動く supported-subset.md と examples を整備。

**完了条件:** 各例が独立再現可能。特に同時更新、入力復元、古いイベント、disabled guard の fixture がある。

### Phase 5: Release preparation

- API/IR 仕様、semantics、診断、CI、ライセンス、package metadata、dry-run。
- v0.1.0 としてリリース可能な状態にする。
- 実公開は開発者の明示的な承認を得たときのみ行う。

### 優先判断

時間が足りなければ、広い型の対応、追加バックエンド、plugin system、最適化、build_runner integration よりも、縦断 E2E と unsupported diagnostics を優先する。

設計のうち不成立と判明した点は、原因・代替・影響を ADR 等に残す。勝手に異なる意味論へ変更しない。テストを実行した結果、未対応 feature、既知の欠陥、後続タスクを完了報告で明記する。

## 11. 既存プロダクトへの試験導入（将来）

個人 OSS として開発するため、会社のコード、非公開の仕様、テストデータ、運用情報を持ち込まない。公開可能な独自サンプルを利用する。所属先の OSS 公開、知的財産等の規定は開発者が事前に確認する。

会社で試験導入する段階では、既に Quint 化されている小規模なステートマシンを選び、次の三者を比較する。

1. 既存の手書き Dart 実装。
2. 新ツールが生成した Dart 実装。
3. 元の Quint 仕様の trace。

既存 MBT 基盤も活用する。コード生成とテスト基盤の全面刷新を同時に行わず、手書きの pure state machine を段階的に置き換える。アプリと生成コードの接続を確認し、通常の機能 PR では生成コードを逐一レビューしない方針を試す。

100 万行規模の全体を変換することは目標でない。純粋な reducer の数、モデルの抽象度、データ型、effect の境界から適用可能性を評価する。導入評価には対応モデル数、手書き adapter の削減、レビュー対象の変更量、CI 時間、変換・MBT で見つけた欠陥、unsupported diagnostics を利用する。実測前に削減率を断言しない。

## 12. 既存 OSS / 技術の採用方針

| 技術 | 方針 |
|---|---|
| 公式 Quint CLI / typed IR | 採用。構文解析・型検査を自作しない。 |
| ITF | 採用。トレース共通形式。 |
| Quint Connect | Rust とコミュニティの実装を Dart MBT library の参考にする。 |
| quint-mbt-kit | 独立 runner の候補。必須とはしない。 |
| @quint-machine/core | JSON model と TypeScript scaffolding の先行例。限定的な IR/フロントエンド流用を検討。 |
| earnest_quint / earnest_ir | Quint → モデル検査用 IR の先行例。有限ドメイン・型の意味論を参考にする。 |
| TLA+ Transmutation | 形式仕様から実行コードとテストを生成する実装の参考。 |
| B2Program / PGo | 多言語コード生成と subset compiler の参考。 |
| SCXML / fsmc / MLIR | 必須依存にしない。意味論・対象が異なる可能性があり、MVP には過剰。 |
| code_builder / dart_style | Dart emitter の第一候補。 |
| build_runner | 後続の開発時 integration。 |

既存ツールに関する情報は調査時点の公開ドキュメントに基づく。本設計書の作成段階ではインストール・動作検証・ソース監査を行っていない。変換処理の流用は実際に公開ソース、ライセンス、互換性、維持コストを確認してから決める。

### 参考資料

- Quint CLI: https://quint.sh/docs/quint
- Quint MBT: https://quint.sh/docs/model-based-testing
- Quint Connect 他言語実装: https://quint.sh/docs/model-based-testing/other-languages
- Quint: https://github.com/quint-co/quint
- Quint IR API 提案: https://github.com/quint-co/quint/issues/2071
- Informal Trace Format: https://apalache-mc.org/docs/adr/015adr-trace.html
- quint-mbt-kit: https://github.com/senna-lang/quint-mbt-kit
- @quint-machine/core: https://www.npmjs.com/package/@quint-machine/core
- earnest_quint: https://docs.rs/earnest_quint/
- earnest_ir: https://docs.rs/earnest_ir/
- TLA+ Transmutation: https://github.com/bugarela/tla-transmutation
- PGo: https://github.com/DistCompiler/pgo
- B2Program: https://github.com/favu100/b2program
- fsmc: https://github.com/simoneCavalleri/fsmc
- code_builder: https://pub.dev/packages/code_builder
- dart_style: https://pub.dev/packages/dart_style
- build_runner: https://pub.dev/packages/build_runner
- 背景となる公開記事: https://techblog.demae-can.co.jp/entry/20261223/1797987600

## 13. Orca の作業完了報告

以下の成果物を提出する。

- Monorepo（TypeScript frontend、Dart backend、Dart MBT runtime）。
- IR schema、実行意味論、対応サブセット仕様。
- 動作する公開可能なサンプル、生成手順、CLI/API。
- CI 設定、Conformance Tests と negative controls、実際の実行結果。
- npm / pub.dev の公開準備の結果。実公開の有無を明示。
- 設計からの変更、その理由、未対応機能、既知の欠陥、今後のタスク。

AI はこのプロジェクトの開発に使ってよいが、利用者が日常的に Quint 仕様から実装とテストを生成する処理には AI を一切必要としないこと。
