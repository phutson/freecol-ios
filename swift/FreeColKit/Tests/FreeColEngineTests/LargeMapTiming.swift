import Foundation
import FreeColCore
import FreeColEngine
import Testing

/// Times turns on the largest map.  Run only when asked for
/// (FREECOL_TIMING=1), as it takes a while and checks nothing.
struct LargeMapTiming {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["FREECOL_TIMING"] != nil))
    func endTurns() async throws {
        let size = Int(ProcessInfo.processInfo.environment["FREECOL_MAPSIZE"] ?? "200") ?? 200
        let turns = Int(ProcessInfo.processInfo.environment["FREECOL_TURNS"] ?? "5") ?? 5
        let clock = ContinuousClock()
        var start = clock.now
        let engine = try GameEngine(newGame: GameEngineTests.data,
                                    options: ["model.option.mapWidth": .integer(size),
                                              "model.option.mapHeight": .integer(size)],
                                    seed: 3, playerName: "Player", messages: GameEngineTests.english)
        print("TIMING new game \(size)x\(size): \(clock.now - start)")
        for t in 1...turns {
            start = clock.now
            _ = try await engine.endTurn()
            print("TIMING end turn \(t): \(clock.now - start)")
        }
        start = clock.now
        _ = await engine.snapshot()
        print("TIMING snapshot: \(clock.now - start)")
    }
}
