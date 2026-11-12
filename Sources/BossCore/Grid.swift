/// Matrix shape for n live tiles: 2x2 up to 4, then 3x2, 3x3, 4x3, 5x3 (cols x rows).
public func gridShape(_ n: Int) -> (cols: Int, rows: Int) {
    switch n {
    case ...4: (2, 2)
    case 5...6: (3, 2)
    case 7...9: (3, 3)
    case 10...12: (4, 3)
    default: (5, 3)
    }
}

/// Idle mascot scene for the nth empty slot: neighbours differ, and the set rotates every epoch (~45 s).
public func mascotScene(slot: Int, epoch: Int, count: Int) -> Int {
    precondition(count > 0 && slot >= 0)
    return ((slot + epoch) % count + count) % count
}

/// Scene shown after a click on the mascot: the next one, wrapping, never the same twice in a row.
public func nextMascotScene(after current: Int, count: Int) -> Int {
    precondition(count > 0)
    return count == 1 ? 0 : ((current + 1) % count + count) % count
}
