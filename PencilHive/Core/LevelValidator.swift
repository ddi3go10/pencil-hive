import CoreGraphics
import Foundation

/// Static checks that catch broken level data before it ships.
enum LevelValidator {
    static func validate(_ level: LevelDefinition) -> [String] {
        var problems: [String] = []
        func fail(_ message: String) { problems.append("Level \(level.id): \(message)") }

        // Absurd numbers would overflow or take forever in the checks below, so refuse them first.
        func outOfRange(_ name: String, _ value: Int, _ range: ClosedRange<Int>) {
            if !range.contains(value) { fail("\(name) \(value) is outside \(range.lowerBound)...\(range.upperBound)") }
        }
        outOfRange("boardRadius", level.boardRadius, 0...20)
        outOfRange("pencilSize", level.pencilSize, 2...50)
        outOfRange("maxStackHeight", level.maxStackHeight, 1...100)
        outOfRange("trayCount", level.trayCount, 1...8)
        outOfRange("supply size", level.supply.count, 0...2_000)
        outOfRange("prefilled count", level.prefilled.count, 0...2_000)
        outOfRange("removed count", level.removed.count, 0...2_000)
        outOfRange("artwork region count", level.artwork.regions.count, 0...500)
        outOfRange("undo boosters", level.boosters.undo, 0...99)
        outOfRange("hammer boosters", level.boosters.hammer, 0...99)
        outOfRange("refresh boosters", level.boosters.refresh, 0...99)
        if let limit = level.moveLimit { outOfRange("moveLimit", limit, 1...1_000) }
        let cellLimit = -100...100
        for cell in level.removed + level.prefilled.map(\.cell) where !cellLimit.contains(cell.q) || !cellLimit.contains(cell.r) {
            fail("cell \(cell) is far outside the board")
        }
        for stack in level.supply + level.prefilled.map(\.stack) where stack.height > 1_000 { fail("a stack has \(stack.height) tiles") }
        if !problems.isEmpty { return problems }

        if level.maxStackHeight < level.pencilSize { fail("maxStackHeight is smaller than pencilSize") }
        if level.artwork.regions.isEmpty { fail("artwork has no regions") }
        if Set(level.artwork.regions.map(\.id)).count != level.artwork.regions.count { fail("duplicate region ids") }

        func validateShape(_ shape: ArtShape, minPolygonPoints: Int, label: String) {
            switch shape {
            case .polygon(let points):
                if points.count < minPolygonPoints { fail("\(label) polygon has fewer than \(minPolygonPoints) points") }
                if points.contains(where: { !$0.x.isFinite || !$0.y.isFinite }) { fail("\(label) polygon has non-finite coordinates") }
            case let .ellipse(cx, cy, rx, ry):
                if !cx.isFinite || !cy.isFinite || !rx.isFinite || !ry.isFinite || rx <= 0 || ry <= 0 {
                    fail("\(label) ellipse has invalid dimensions")
                }
            case let .rect(x, y, w, h, radius):
                if !x.isFinite || !y.isFinite || !w.isFinite || !h.isFinite || !radius.isFinite || w <= 0 || h <= 0 || radius < 0 {
                    fail("\(label) rect has invalid dimensions")
                }
            }
        }
        for region in level.artwork.regions {
            validateShape(region.shape, minPolygonPoints: 3, label: "region \(region.id)")
        }
        for (index, shape) in level.artwork.lineArt.enumerated() {
            validateShape(shape, minPolygonPoints: 2, label: "lineArt \(index)")
        }

        if level.removed.count != Set(level.removed).count { fail("duplicate removed cells") }
        let origin = HexCoord(q: 0, r: 0)
        for cell in level.removed where cell.distance(to: origin) > level.boardRadius {
            fail("removed cell \(cell) is outside boardRadius \(level.boardRadius)")
        }

        let board = level.makeInitialBoard()
        if Set(board.cells).count != board.cells.count { fail("duplicate cells") }
        if level.prefilled.count != Set(level.prefilled.map(\.cell)).count { fail("duplicate prefilled cells") }
        for item in level.prefilled {
            if !board.contains(item.cell) { fail("prefilled cell \(item.cell) is not on the board") }
            if item.stack.isEmpty { fail("prefilled stack at \(item.cell) is empty") }
            if item.stack.height > level.maxStackHeight { fail("prefilled stack at \(item.cell) is too tall") }
            if item.stack.topRunLength >= level.pencilSize { fail("prefilled stack at \(item.cell) is already a pencil") }
        }
        if !board.isStable { fail("initial board has touching stacks with the same top colour") }
        if board.emptyCells.count < level.trayCount { fail("not enough empty cells for the first tray") }

        if level.supply.isEmpty { fail("supply is empty") }
        for (index, stack) in level.supply.enumerated() {
            if stack.isEmpty { fail("supply stack \(index) is empty") }
            if stack.height > level.maxStackHeight { fail("supply stack \(index) is too tall") }
            if stack.topRunLength >= level.pencilSize { fail("supply stack \(index) is already a pencil") }
        }
        if let limit = level.moveLimit, limit > level.supply.count {
            fail("moveLimit \(limit) exceeds supply size \(level.supply.count)")
        }

        let budget = level.tileBudget
        for (color, regions) in level.goals {
            let needed = regions * level.pencilSize
            let have = budget[color, default: 0]
            if have < needed { fail("needs \(needed) \(color.rawValue) tiles but only \(have) exist") }
        }
        switch level.starGoal {
        case .chain(let depth):
            if depth < 2 { fail("a chain goal needs a depth of at least 2") }
            if depth > 1_000 { fail("chain goal \(depth) is too large") }
        case .stacks(let limit):
            if limit < 1 { fail("a stacks goal must be positive") }
            let cap = min(level.supply.count, level.moveLimit ?? Int.max)
            if limit < Int.max, limit >= cap { fail("the stacks goal is not below the move cap, so it would be free") }
        case .score(let target):
            if target < 1 { fail("a score goal must be positive") }
            if target > 100_000_000 { fail("score goal \(target) is too large") }
        }
        return problems
    }
}
