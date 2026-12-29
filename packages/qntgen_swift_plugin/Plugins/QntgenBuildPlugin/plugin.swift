import Foundation
import PackagePlugin

private struct QntgenConfig: Decodable {
  let schemaVersion: Int
  let models: [QntgenModel]
}

private struct QntgenModel: Decodable {
  let input: String
  let main: String
  let sourceTarget: String
  let testTarget: String
  let swiftModule: String
}

private enum QntgenPluginMode: String {
  case source
  case test
}

@main
struct QntgenBuildPlugin: BuildToolPlugin {
  func createBuildCommands(context: PluginContext, target: Target) async throws -> [Command] {
    try commands(
      projectRoot: context.package.directoryURL,
      targetName: target.name,
      workDirectory: context.pluginWorkDirectoryURL,
      tool: try context.tool(named: "QntgenPluginRunner").url,
    )
  }
}

#if canImport(XcodeProjectPlugin)
import XcodeProjectPlugin

extension QntgenBuildPlugin: XcodeBuildToolPlugin {
  func createBuildCommands(context: XcodePluginContext, target: XcodeTarget) throws -> [Command] {
    try commands(
      projectRoot: context.xcodeProject.directoryURL,
      targetName: target.displayName,
      workDirectory: context.pluginWorkDirectoryURL,
      tool: try context.tool(named: "QntgenPluginRunner").url,
    )
  }
}
#endif

private func commands(
  projectRoot: URL,
  targetName: String,
  workDirectory: URL,
  tool: URL,
) throws -> [Command] {
  let configURL = projectRoot.appendingPathComponent("qntgen.json")
  guard FileManager.default.fileExists(atPath: configURL.path) else { return [] }
  let config = try JSONDecoder().decode(QntgenConfig.self, from: Data(contentsOf: configURL))
  guard config.schemaVersion == 1 else {
    throw QntgenPluginError("qntgen.json schemaVersion must be 1.")
  }

  var outputs = Set<String>()
  var commands: [Command] = []
  for model in config.models {
    let mode: QntgenPluginMode
    switch targetName {
    case model.sourceTarget:
      mode = .source
    case model.testTarget:
      mode = .test
    default:
      continue
    }

    guard !model.main.isEmpty, !model.sourceTarget.isEmpty, !model.testTarget.isEmpty,
      !model.swiftModule.isEmpty
    else {
      throw QntgenPluginError("Each model requires main, sourceTarget, testTarget, and swiftModule.")
    }
    guard !model.input.hasPrefix("/"),
      !model.input.split(separator: "/").contains(".."),
      model.input.hasSuffix(".qnt")
    else {
      throw QntgenPluginError("Model input must be a project-relative .qnt path: \(model.input)")
    }

    let inputURL = projectRoot.appendingPathComponent(model.input).standardizedFileURL
    guard inputURL.path.hasPrefix(projectRoot.standardizedFileURL.path + "/"),
      FileManager.default.fileExists(atPath: inputURL.path)
    else {
      throw QntgenPluginError("Quint input does not exist inside the project: \(model.input)")
    }

    let baseName = swiftFileBaseName(model.main)
    let suffix = mode == .source ? ".swift" : "_mbt_tests.swift"
    let outputURL = workDirectory
      .appendingPathComponent(baseName, isDirectory: true)
      .appendingPathComponent(baseName + suffix)
    guard outputs.insert(outputURL.path).inserted else {
      throw QntgenPluginError("Multiple qntgen models produce the same output: \(outputURL.lastPathComponent)")
    }

    var arguments = [
      "--mode", mode.rawValue,
      "--project-root", projectRoot.path,
      "--input", inputURL.path,
      "--main", model.main,
      "--output-directory", outputURL.deletingLastPathComponent().path,
    ]
    if mode == .test { arguments += ["--swift-module", model.swiftModule] }
    var environment: [String: String] = [:]
    for key in ["PATH", "QNTGEN_CLI", "QNTGEN_NODE"] {
      if let value = ProcessInfo.processInfo.environment[key] { environment[key] = value }
    }
    commands.append(
      .buildCommand(
        displayName: "qntgen: generating \(outputURL.lastPathComponent)",
        executable: tool,
        arguments: arguments,
        environment: environment,
        inputFiles: [configURL, inputURL] + generatorDependencyInputs(projectRoot: projectRoot),
        outputFiles: [outputURL],
      ),
    )
  }
  return commands
}

private func generatorDependencyInputs(projectRoot: URL) -> [URL] {
  let fileManager = FileManager.default
  var inputs: [String: URL] = [:]
  func add(_ url: URL) {
    let resolved = url.standardizedFileURL.resolvingSymlinksInPath()
    if fileManager.fileExists(atPath: resolved.path) { inputs[resolved.path] = resolved }
  }

  let configuredCLI = ProcessInfo.processInfo.environment["QNTGEN_CLI"]
  let cliURL = configuredCLI.map {
    URL(fileURLWithPath: $0, relativeTo: projectRoot).standardizedFileURL.resolvingSymlinksInPath()
  } ?? projectRoot.appendingPathComponent("node_modules/@shunirr/qntgen/dist/cli/index.js")
  let qntgenRoot = cliURL
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .deletingLastPathComponent()
  add(qntgenRoot.appendingPathComponent("package.json"))
  let distURL = qntgenRoot.appendingPathComponent("dist", isDirectory: true)
  if let enumerator = fileManager.enumerator(at: distURL, includingPropertiesForKeys: nil) {
    for case let fileURL as URL in enumerator where ["js", "json"].contains(fileURL.pathExtension) {
      add(fileURL)
    }
  }

  var roots = [projectRoot]
  if qntgenRoot.path != projectRoot.path { roots.append(qntgenRoot) }
  for root in roots {
    var current = root.standardizedFileURL
    while true {
      add(current.appendingPathComponent("package-lock.json"))
      add(current.appendingPathComponent("pnpm-lock.yaml"))
      add(current.appendingPathComponent("yarn.lock"))
      add(current.appendingPathComponent("node_modules/@informalsystems/quint/package.json"))
      let parent = current.deletingLastPathComponent()
      if parent.path == current.path { break }
      current = parent
    }
  }
  return inputs.values.sorted { $0.path < $1.path }
}

private func swiftFileBaseName(_ source: String) -> String {
  let first = source.replacingOccurrences(
    of: "([a-z0-9])([A-Z])",
    with: "$1 $2",
    options: .regularExpression,
  )
  let spaced = first.replacingOccurrences(
    of: "([A-Z])([A-Z][a-z])",
    with: "$1 $2",
    options: .regularExpression,
  )
  let regex = try! NSRegularExpression(pattern: "[A-Za-z0-9]+")
  let range = NSRange(spaced.startIndex..<spaced.endIndex, in: spaced)
  let words = regex.matches(in: spaced, range: range).compactMap { match -> String? in
    guard let range = Range(match.range, in: spaced) else { return nil }
    return String(spaced[range]).lowercased()
  }
  return words.isEmpty ? "quint_module" : words.joined(separator: "_")
}

private struct QntgenPluginError: Error, CustomStringConvertible {
  let description: String
  init(_ description: String) { self.description = description }
}
