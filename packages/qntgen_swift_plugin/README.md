# qntgen SwiftPM build plugin

`QntgenBuildPlugin` invokes the qntgen npm CLI as part of a Swift target build.
Generated Swift source and XCTest files live in SwiftPM's plugin build output,
so they do not need to be committed to the app repository.

The plugin requires Node.js 24, `@shunirr/qntgen`, and its peer dependency
`@informalsystems/quint` to be installed in the app repository. It does not
install or update npm packages during a build.

Create `qntgen.json` in the app repository root:

```json
{
  "schemaVersion": 1,
  "models": [
    {
      "input": "Specs/counter.qnt",
      "main": "counter",
      "sourceTarget": "MyApp",
      "testTarget": "MyAppTests",
      "swiftModule": "MyApp"
    }
  ]
}
```

Add qntgen's repository as a Swift package dependency, then apply the plugin
to both the app and test targets in `Package.swift`:

```swift
let package = Package(
  name: "MyApp",
  dependencies: [
    .package(url: "https://github.com/shunirr/qntgen.git", from: "0.2.1"),
    .package(url: "https://github.com/attaswift/BigInt.git", exact: "6.0.1"),
  ],
  targets: [
    .target(
      name: "MyApp",
      dependencies: [.product(name: "BigInt", package: "BigInt")],
      plugins: [.plugin(name: "QntgenBuildPlugin", package: "qntgen")],
    ),
    .testTarget(
      name: "MyAppTests",
      dependencies: ["MyApp", .product(name: "BigInt", package: "BigInt")],
      plugins: [.plugin(name: "QntgenBuildPlugin", package: "qntgen")],
    ),
  ],
)
```

The test target uses the generated `@testable import` harness. Quint traces
can be replayed by setting `QUINT_MBT_TRACE_DIR` when running `swift test`.
Generated types conform to `Hashable` and `Sendable`, so states can be used in
sets for BFS checks and across Swift 6 concurrency boundaries. If a deep model
cannot cover every action with the chosen trace campaign, relax action coverage
with `QUINT_MBT_ALLOW_UNCOVERED=true` at test runtime; do not use relaxed runs
as conformance evidence.

For an Xcode project, add this package as a package dependency and apply
`QntgenBuildPlugin` to the app and test targets in the Xcode target editor's
Build Tool Plug-ins section. `sourceTarget` and `testTarget` match the target
display names shown in Xcode. Add `Specs/counter.qnt` and `qntgen.json` to the
project repository; the plugin reads the configuration and declared model
inputs without copying generated code into source control.
