import Foundation

/// Depth-first search over placements. Used by tests and the level tool to prove a level can be
/// won without boosters; it is not part of normal play.
struct Solver {
    struct Move: Equatable {
        let stack: TileStack
        let cell: HexCoord
    }

    struct Result {
        let moves: [Move]?
        let nodesVisited: Int
        let exhausted: Bool
        var isSolvable: Bool { moves != nil }
    }

    let level: LevelDefinition
    let nodeLimit: Int

    init(level: LevelDefinition, nodeLimit: Int = 2_000_000) {
        self.level = level
        self.nodeLimit = nodeLimit
    }

    /// Finds a win without boosters. With `goal`, only a win that also meets the level's star goal
    /// counts, which proves the second star can actually be earned.
    func solve(requiring goal: StarGoal? = nil) -> Result {
        var visited = Set<SearchKey>()
        var nodes = 0
        var hitLimit = false
        var path: [Move] = []

        func search(_ engine: GameEngine) -> Bool {
            if case .won = engine.state.status { return goal.map { $0.isMet(by: engine.state) } ?? true }
            guard engine.state.status.isPlaying else { return false }
            if case .stacks(let limit)? = goal, engine.state.movesUsed >= limit { return false }
            guard canStillWin(engine) else { return false }
            if nodes >= nodeLimit {
                hitLimit = true
                return false
            }
            nodes += 1
            guard visited.insert(key(of: engine, goal: goal)).inserted else { return false }

            var candidates: [(engine: GameEngine, move: Move, rank: Int)] = []
            var seenStacks = Set<TileStack>()
            for slot in engine.state.tray.indices {
                guard let stack = engine.state.tray[slot], seenStacks.insert(stack).inserted else { continue }
                for cell in engine.legalCells {
                    var next = engine
                    next.place(slot: slot, at: cell)
                    var rank = next.state.filledRegions.count * 10_000 - next.state.board.tileCount * 10 + next.state.score / 10
                    switch goal {
                    case .chain(let depth)?: rank += min(next.state.bestChain + 1, depth) * 50_000
                    case .score?: rank += next.state.score * 20
                    default: break
                    }
                    candidates.append((next, Move(stack: stack, cell: cell), rank))
                }
            }
            candidates.sort { $0.rank > $1.rank }
            for candidate in candidates {
                path.append(candidate.move)
                if search(candidate.engine) { return true }
                path.removeLast()
                if hitLimit { return false }
            }
            return false
        }

        var start = GameEngine(level: level)
        start.recordHistory = false
        let solved = search(start)
        return Result(moves: solved ? path : nil, nodesVisited: nodes, exhausted: !hitLimit)
    }

    /// Cheap pruning: every colour still needs enough tiles left on the board and in supply.
    private func canStillWin(_ engine: GameEngine) -> Bool {
        engine.hasEnoughTilesToWin
    }

    private struct SearchKey: Hashable {
        let stacks: [HexCoord: TileStack]
        let tray: [TileStack]
        let queueCount: Int
        let movesUsed: Int
        let remainingGoals: [TileColor: Int]
        let goalProgress: Int
    }

    private func key(of engine: GameEngine, goal: StarGoal?) -> SearchKey {
        // Two routes to the same board and supply can still differ in how many regions they filled
        // (e.g. one oversized pencil vs. two exact ones), or in goal-specific history. Once a
        // monotonic chain or score goal is met, higher values are equivalent for reaching a win.
        let goalProgress: Int
        switch goal {
        case .chain(let depth)?: goalProgress = min(engine.state.bestChain + 1, depth)
        case .score(let target)?: goalProgress = min(engine.state.score, target)
        default: goalProgress = 0
        }
        let tray = engine.state.trayStacks.sorted { $0.tiles.lexicographicallyPrecedes($1.tiles) }
        return SearchKey(
            stacks: engine.state.board.stacks,
            tray: tray,
            queueCount: engine.state.queue.count,
            movesUsed: engine.state.movesUsed,
            remainingGoals: engine.remainingGoals,
            goalProgress: goalProgress
        )
    }
}
