// swift-tools-version: 6.0

import PackageDescription

let package = Package(
  name: "qntgen",
  products: [
    .plugin(name: "QntgenBuildPlugin", targets: ["QntgenBuildPlugin"]),
  ],
  targets: [
    .plugin(
      name: "QntgenBuildPlugin",
      capability: .buildTool(),
      dependencies: ["QntgenPluginRunner"],
      path: "packages/qntgen_swift_plugin/Plugins/QntgenBuildPlugin",
    ),
    .executableTarget(
      name: "QntgenPluginRunner",
      path: "packages/qntgen_swift_plugin/Sources/QntgenPluginRunner",
    ),
  ],
)
