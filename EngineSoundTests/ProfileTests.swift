import XCTest
@testable import EngineSound

enum TestProfiles {
    /// The bundled v8 profile, loaded exactly the way the app loads it.
    static func v8() throws -> EngineProfile {
        let all = try EngineProfileLoader.loadAll(bundle: .main)
        return try XCTUnwrap(all.first { $0.id == "v8" }, "v8 profile not found in bundle Engines/")
    }
}

final class ProfileTests: XCTestCase {
    func testV8DecodesFromBundleEnginesFolderWithEveryField() throws {
        let p = try TestProfiles.v8()

        let dir = try XCTUnwrap(p.directory)
        XCTAssertEqual(dir.lastPathComponent, "v8")
        XCTAssertEqual(dir.deletingLastPathComponent().lastPathComponent, "Engines")

        XCTAssertEqual(p.id, "v8")
        XCTAssertEqual(p.name, "V8")
        XCTAssertEqual(p.cylinders, 8)
        XCTAssertEqual(p.idleRPM, 800)
        XCTAssertEqual(p.redlineRPM, 7000)
        XCTAssertEqual(p.gearRatios, [3.8, 2.3, 1.6, 1.2, 1.0, 0.82])
        XCTAssertEqual(p.finalDrive, 3.4)
        XCTAssertEqual(p.shiftUpRPM, EngineProfile.ShiftUpRPM(low: 2500, high: 6500))
        XCTAssertEqual(p.shiftDownRPM, 1300)
        XCTAssertEqual(p.tireRadius, 0.33)
        XCTAssertEqual(p.popSamples, ["pop1.caf", "pop2.caf"])

        let expectedRPMs: [Double] = [800, 1000, 1250, 1550, 1950, 2450, 3050, 3800, 4750, 5900, 7000]
        XCTAssertEqual(p.loops.count, expectedRPMs.count * 2)
        for rpm in expectedRPMs {
            for load in [true, false] {
                let name = "v8_\(Int(rpm))_\(load ? "on" : "off").caf"
                let loop = try XCTUnwrap(p.loops.first { $0.file == name }, "missing \(name)")
                XCTAssertEqual(loop.rpm, rpm)
                XCTAssertEqual(loop.load, load)
                XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent(name).path))
            }
        }
    }

    func testShiftUpRPMInterpolatesByThrottleAndAcceptsSingleNumber() throws {
        let range = EngineProfile.ShiftUpRPM(low: 2500, high: 6500)
        XCTAssertEqual(range.at(throttle: 0), 2500)
        XCTAssertEqual(range.at(throttle: 0.25), 3500)
        XCTAssertEqual(range.at(throttle: 1), 6500)
        XCTAssertEqual(range.at(throttle: 7), 6500)

        let single = try JSONDecoder().decode(EngineProfile.ShiftUpRPM.self, from: Data("4000".utf8))
        XCTAssertEqual(single, EngineProfile.ShiftUpRPM(low: 4000, high: 4000))
    }

    func testTireRadiusDefaultsWhenAbsent() throws {
        let json = """
        {"id":"x","name":"X","cylinders":4,"idleRPM":900,"redlineRPM":6000,"gearRatios":[3,2],
         "finalDrive":4,"shiftUpRPM":{"low":2000,"high":5000},"shiftDownRPM":1200,
         "loops":[{"rpm":1000,"load":true,"file":"x_1000_on.caf"}],"popSamples":[]}
        """
        let p = try JSONDecoder().decode(EngineProfile.self, from: Data(json.utf8))
        XCTAssertEqual(p.tireRadius, 0.33)
    }

    func testValidationRejectsBrokenProfiles() throws {
        let good = try TestProfiles.v8()
        XCTAssertNoThrow(try EngineProfileLoader.validate(good))

        var unsorted = good
        unsorted.loops.swapAt(0, 2) // two "on" loops out of order
        XCTAssertThrowsError(try EngineProfileLoader.validate(unsorted))

        var idleAboveRedline = good
        idleAboveRedline.idleRPM = 8000
        XCTAssertThrowsError(try EngineProfileLoader.validate(idleAboveRedline))

        var missingFile = good
        missingFile.loops[0].file = "nope.caf"
        XCTAssertThrowsError(try EngineProfileLoader.validate(missingFile))
    }
}
