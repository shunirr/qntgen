
final class TraceValidationTests: XCTestCase {
  func testDuplicateKeysRespectObjectScopesAndEscaping() throws {
    func check(_ json: String) throws {
      try validateUniqueKeys(in: Data(json.utf8))
    }
    XCTAssertNoThrow(try check(#"[{"a":"b:c"},{"a":{"a":0}}]"#))
    XCTAssertThrowsError(try check(#"{"outer":{"a":0,"\u0061":0}}"#))
  }

  func testInvalidValuesAndUnusedPicks() throws {
    XCTAssertNoThrow(try validateStateMetadata(["mbt::nondetPicks": ["input": ["tag": "Some", "value": ["tag": ["#bigint": "1"]]]]], index: 1))
    XCTAssertThrowsError(try decodeBigInt(["#bigint": "+1"]))
    XCTAssertThrowsError(try decodeBigInt(["#bigint": "1", "extra": ""]))
    XCTAssertThrowsError(try decodeBool(NSNumber(value: 1)))
    XCTAssertTrue(try decodeBool(true))
    XCTAssertThrowsError(try decodeUnit(["#tup": [], "extra": ""]))
    XCTAssertThrowsError(try validateStateMetadata(["mbt::nondetPicks": ["unused": ["tag": "Some", "value": ["bad": NSNull()]]]], index: 0))
    XCTAssertThrowsError(try validateStateMetadata(["#meta": ["index": false], "mbt::nondetPicks": [:]], index: 0))
  }

  func testRelaxedCoverageRequiresAReplayedStep() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let trace = ##"{"#meta":{"format":"ITF"},"vars":["count"],"states":[{"count":{"#bigint":"0"},"mbt::actionTaken":"init","mbt::nondetPicks":{}}]}"##
    try Data(trace.utf8).write(to: directory.appendingPathComponent("init.itf.json"))
    XCTAssertThrowsError(try replayOfficialTraces(in: directory, machine: CounterModel.CounterMachine())) {
      XCTAssertEqual(String(describing: $0), "Quint traces did not replay any steps")
    }
  }
}
