import Foundation

struct DocumentSelection: Equatable {
    var ids: Set<UUID> = []
    var anchor: UUID?
    let togglesOnClick: Bool

    mutating func select(_ id: UUID, visible: [UUID], extendingRange: Bool, addingRange: Bool) {
        if extendingRange {
            guard let index = visible.firstIndex(of: id) else { return }
            let anchorIndex = anchor.flatMap { visible.firstIndex(of: $0) }
            let start = anchorIndex ?? index
            let range = Set(visible[min(start, index)...max(start, index)])
            ids = addingRange ? ids.union(range) : range
            if anchorIndex == nil { anchor = id }
        } else {
            if !ids.insert(id).inserted { ids.remove(id) }
            anchor = id
        }
    }

    mutating func selectAll(_ visible: [UUID]) {
        ids = Set(visible)
        anchor = visible.first
    }

    mutating func restrict(to visible: Set<UUID>) {
        ids.formIntersection(visible)
        if let anchor, !visible.contains(anchor) { self.anchor = nil }
    }
}
