import Foundation

// Keep this entry point out of main.swift so @main compiles on older Xcode
// build systems that do not pass -parse-as-library to executable targets.
@main
enum QntgenPluginRunner {
  static func main() {
    do {
      try run(arguments: Array(CommandLine.arguments.dropFirst()))
    } catch {
      FileHandle.standardError.write(Data("qntgen SwiftPM plugin: \(error)\n".utf8))
      exit(1)
    }
  }

  private static func run(arguments: [String]) throws {
    guard arguments.count.isMultiple(of: 2) else {
      throw RunnerError("Invalid plugin runner arguments.")
    }
    var options: [String: String] = [:]
    for pair in stride(from: 0, to: arguments.count, by: 2) {
      options[arguments[pair]] = arguments[pair + 1]
    }
    guard let mode = options["--mode"], mode == "source" || mode == "test",
      let projectRoot = options["--project-root"],
      let input = options["--input"],
      let main = options["--main"],
      let outputDirectory = options["--output-directory"]
    else {
      throw RunnerError("Missing required plugin runner arguments.")
    }
    let swiftModule = options["--swift-module"]
    if mode == "test" && swiftModule == nil {
      throw RunnerError("Test generation requires --swift-module.")
    }

    let rootURL = URL(fileURLWithPath: projectRoot, isDirectory: true)
    let cliURL = try locateQntgenCLI(projectRoot: rootURL)
    let nodeURL = try locateNode()
    let outputURL = URL(fileURLWithPath: outputDirectory, isDirectory: true)
    try FileManager.default.createDirectory(at: outputURL, withIntermediateDirectories: true)

    var command = [
      cliURL.path,
      "generate", input,
      "--main", main,
      "--target", "swift",
    ]
    var stagingURL: URL?
    if mode == "test" {
      let staging = outputURL.deletingLastPathComponent()
        .appendingPathComponent(".qntgen-source-stage-\(UUID().uuidString)", isDirectory: true)
      stagingURL = staging
      command += ["--out", staging.path, "--test-out", outputDirectory, "--swift-module", swiftModule!]
    } else {
      command += ["--out", outputDirectory]
    }
    defer {
      if let stagingURL { try? FileManager.default.removeItem(at: stagingURL) }
    }

    let process = Process()
    process.executableURL = nodeURL
    process.arguments = command
    process.currentDirectoryURL = rootURL
    var processEnvironment = ProcessInfo.processInfo.environment
    let nodeDirectory = nodeURL.deletingLastPathComponent().path
    let inheritedPath = processEnvironment["PATH"] ?? ""
    if !inheritedPath.split(separator: ":").contains(where: { String($0) == nodeDirectory }) {
      processEnvironment["PATH"] = inheritedPath.isEmpty
        ? nodeDirectory
        : nodeDirectory + ":" + inheritedPath
    }
    process.environment = processEnvironment
    process.standardOutput = FileHandle.standardOutput
    process.standardError = FileHandle.standardError
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
      throw RunnerError("qntgen exited with status \(process.terminationStatus).")
    }
  }

  private static func locateQntgenCLI(projectRoot: URL) throws -> URL {
    if let configured = ProcessInfo.processInfo.environment["QNTGEN_CLI"] {
      let url = URL(fileURLWithPath: configured, relativeTo: projectRoot).standardizedFileURL
      guard FileManager.default.isExecutableFile(atPath: url.path) || FileManager.default.fileExists(atPath: url.path) else {
        throw RunnerError("QNTGEN_CLI does not point to a file: \(url.path)")
      }
      return url
    }
    let candidate = projectRoot.appendingPathComponent("node_modules/@shunirr/qntgen/dist/cli/index.js")
    guard FileManager.default.fileExists(atPath: candidate.path) else {
      throw RunnerError("Install @shunirr/qntgen in the project with npm or pnpm, or set QNTGEN_CLI.")
    }
    return candidate
  }

  private static func locateNode() throws -> URL {
    let environment = ProcessInfo.processInfo.environment
    if let configured = environment["QNTGEN_NODE"] {
      let url = URL(fileURLWithPath: configured)
      guard FileManager.default.isExecutableFile(atPath: url.path) else {
        throw RunnerError("QNTGEN_NODE is not executable: \(url.path)")
      }
      return url
    }
    guard let path = environment["PATH"] else { throw RunnerError("PATH is unavailable; set QNTGEN_NODE.") }
    for directory in path.split(separator: ":") {
      let candidate = URL(fileURLWithPath: String(directory), isDirectory: true).appendingPathComponent("node")
      if FileManager.default.isExecutableFile(atPath: candidate.path) { return candidate }
    }
    throw RunnerError("Node.js was not found on PATH; set QNTGEN_NODE to the Node 24 executable.")
  }
}

private struct RunnerError: Error, CustomStringConvertible {
  let description: String
  init(_ description: String) { self.description = description }
}
