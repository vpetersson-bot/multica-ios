import Foundation

/// A read-only Yjs replica.
///
/// It integrates v1 updates exactly as `yjs` does (`Item.integrate`, the
/// YATA conflict resolution, item splitting and delete sets), so it converges
/// on the same document as every other replica whatever order the updates
/// arrive in. Updates that depend on structs not seen yet wait until those
/// arrive. It never creates content, so it can never write anything into a
/// shared document: its sync replies are always empty.
public final class YDocument {
    public enum IntegrityError: Error, Equatable {
        /// An update referred to a struct this replica cannot find.
        case missingStruct(YID)
    }

    private var store: [UInt64: [YItem]] = [:]
    private var roots: [String: YType] = [:]
    private var pending: [UInt64: [YItem]] = [:]
    private var pendingDeletes = YDeleteSet()

    public init() {}

    // MARK: State

    /// The next clock expected from each client.
    public var stateVector: [UInt64: Int] {
        store.compactMapValues { structs in structs.last.map { $0.id.clock + $0.length } }
    }

    public func encodeStateVector() -> [UInt8] { yEncodeStateVector(stateVector) }

    /// Structs or deletions held back until what they depend on arrives.
    public var hasPending: Bool { pending.values.contains { !$0.isEmpty } || !pendingDeletes.isEmpty }

    private func state(of client: UInt64) -> Int {
        guard let last = store[client]?.last else { return 0 }
        return last.id.clock + last.length
    }

    // MARK: Applying updates

    /// Integrates a v1 update. Throws on bytes that are not a Yjs update, or
    /// on an update inconsistent with what this replica holds; the caller
    /// should then start over from a fresh replica.
    public func apply(update bytes: [UInt8]) throws {
        let update = try YUpdate(bytes: bytes)
        for (client, structs) in update.structs where !structs.isEmpty {
            var list = pending[client] ?? []
            list.append(contentsOf: structs)
            list.sort { $0.id.clock < $1.id.clock }
            pending[client] = list
        }
        try integratePending()
        for (client, ranges) in update.deleteSet.clients {
            for range in ranges { pendingDeletes.add(client: client, clock: range.clock, length: range.length) }
        }
        try applyPendingDeletes()
    }

    private func integratePending() throws {
        var progress = true
        while progress {
            progress = false
            for client in Array(pending.keys) {
                guard var list = pending[client] else { continue }
                while let head = list.first {
                    let local = state(of: client)
                    if head.id.clock + head.length <= local {
                        // Already held, from an earlier or overlapping update.
                        list.removeFirst()
                        progress = true
                        continue
                    }
                    if head.id.clock > local || !dependenciesMet(head) { break }
                    list.removeFirst()
                    try integrate(head, offset: local - head.id.clock)
                    progress = true
                }
                pending[client] = list.isEmpty ? nil : list
            }
        }
    }

    /// `Item.getMissing`, the check half: are origin, right origin and parent here?
    private func dependenciesMet(_ item: YItem) -> Bool {
        if item.isGC { return true }
        let own = item.id.client
        if let origin = item.origin, origin.client != own, origin.clock >= state(of: origin.client) { return false }
        if let right = item.rightOrigin, right.client != own, right.clock >= state(of: right.client) { return false }
        if case .item(let parent) = item.parent, parent.client != own, parent.clock >= state(of: parent.client) { return false }
        return true
    }

    private func integrate(_ item: YItem, offset: Int) throws {
        if item.isGC {
            if offset > 0 {
                item.id.clock += offset
                item.length -= offset
                item.content = .deleted(item.length)
            }
            addStruct(item)
            return
        }
        // `getMissing`, the resolve half.
        if let origin = item.origin {
            let left = try cleanEnd(origin)
            item.left = left
            item.origin = left.lastID
        }
        if let rightOrigin = item.rightOrigin {
            let right = try cleanStart(rightOrigin)
            item.right = right
            item.rightOrigin = right.id
        }
        var parentType: YType?
        if item.left?.isGC == true || item.right?.isGC == true {
            parentType = nil
        } else {
            switch item.parent {
            case .none:
                if let left = item.left {
                    parentType = left.parentType
                    item.parentSub = left.parentSub
                } else if let right = item.right {
                    parentType = right.parentType
                    item.parentSub = right.parentSub
                }
            case .root(let name):
                parentType = root(name)
            case .item(let id):
                let holder = try find(id)
                if !holder.isGC, case .type(let type) = holder.content { parentType = type }
            case .type(let type):
                parentType = type
            }
        }
        if offset > 0 {
            item.id.clock += offset
            item.left = try cleanEnd(YID(client: item.id.client, clock: item.id.clock - 1))
            item.origin = item.left?.lastID
            item.content = item.content.split(at: offset).1
            item.length -= offset
        }
        guard let parent = parentType else {
            // Its parent was garbage collected, so is it.
            addStruct(YItem(gc: item.id, length: item.length))
            return
        }
        item.parent = .type(parent)
        place(item, in: parent)
    }

    /// `Item.integrate`: find the item's position among concurrent inserts and link it in.
    private func place(_ item: YItem, in parent: YType) {
        if (item.left == nil && (item.right == nil || item.right?.left != nil)) || (item.left != nil && item.left?.right !== item.right) {
            var left = item.left
            var cursor: YItem?
            if let left {
                cursor = left.right
            } else if let sub = item.parentSub {
                cursor = parent.map[sub]
                while let previous = cursor?.left { cursor = previous }
            } else {
                cursor = parent.start
            }
            var conflicting = Set<ObjectIdentifier>()
            var beforeOrigin = Set<ObjectIdentifier>()
            while let other = cursor, other !== item.right {
                beforeOrigin.insert(ObjectIdentifier(other))
                conflicting.insert(ObjectIdentifier(other))
                if item.origin == other.origin {
                    if other.id.client < item.id.client {
                        left = other
                        conflicting.removeAll()
                    } else if item.rightOrigin == other.rightOrigin {
                        break
                    }
                } else if let otherOrigin = other.origin, let originItem = try? find(otherOrigin),
                    beforeOrigin.contains(ObjectIdentifier(originItem))
                {
                    if !conflicting.contains(ObjectIdentifier(originItem)) {
                        left = other
                        conflicting.removeAll()
                    }
                } else {
                    break
                }
                cursor = other.right
            }
            item.left = left
        }
        if let left = item.left {
            item.right = left.right
            left.right = item
        } else {
            var right: YItem?
            if let sub = item.parentSub {
                right = parent.map[sub]
                while let previous = right?.left { right = previous }
            } else {
                right = parent.start
                parent.start = item
            }
            item.right = right
        }
        if let right = item.right {
            right.left = item
        } else if let sub = item.parentSub {
            parent.map[sub] = item
            item.left?.markDeleted()
        }
        addStruct(item)
        if case .type(let type) = item.content { type.item = item }
        if parent.item?.deleted == true || (item.parentSub != nil && item.right != nil) { item.markDeleted() }
    }

    private func applyPendingDeletes() throws {
        let deletes = pendingDeletes
        pendingDeletes = YDeleteSet()
        for (client, ranges) in deletes.clients {
            for range in ranges {
                let local = state(of: client)
                let end = range.clock + range.length
                guard range.clock < local else {
                    pendingDeletes.add(client: client, clock: range.clock, length: range.length)
                    continue
                }
                if local < end { pendingDeletes.add(client: client, clock: local, length: end - local) }
                try delete(client: client, from: range.clock, to: min(end, local))
            }
        }
    }

    private func delete(client: UInt64, from clock: Int, to end: Int) throws {
        guard var index = indexOf(client: client, clock: clock) else {
            throw IntegrityError.missingStruct(YID(client: client, clock: clock))
        }
        if let first = store[client]?[index], !first.deleted, first.id.clock < clock {
            let right = split(first, at: clock - first.id.clock)
            store[client]?.insert(right, at: index + 1)
            index += 1
        }
        while let structs = store[client], index < structs.count {
            let item = structs[index]
            index += 1
            guard item.id.clock < end else { break }
            if !item.deleted {
                if end < item.id.clock + item.length {
                    let right = split(item, at: end - item.id.clock)
                    store[client]?.insert(right, at: index)
                }
                item.markDeleted()
            }
        }
    }

    // MARK: Store

    private func addStruct(_ item: YItem) {
        store[item.id.client, default: []].append(item)
    }

    /// `findIndexSS`: the struct holding `clock`.
    private func indexOf(client: UInt64, clock: Int) -> Int? {
        guard let structs = store[client], !structs.isEmpty else { return nil }
        var low = 0
        var high = structs.count - 1
        while low <= high {
            let mid = (low + high) / 2
            let item = structs[mid]
            if item.id.clock <= clock {
                if clock < item.id.clock + item.length { return mid }
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return nil
    }

    private func find(_ id: YID) throws -> YItem {
        guard let index = indexOf(client: id.client, clock: id.clock), let item = store[id.client]?[index] else {
            throw IntegrityError.missingStruct(id)
        }
        return item
    }

    /// `getItemCleanStart`: the item starting exactly at `id`, splitting if needed.
    private func cleanStart(_ id: YID) throws -> YItem {
        guard let index = indexOf(client: id.client, clock: id.clock), let item = store[id.client]?[index] else {
            throw IntegrityError.missingStruct(id)
        }
        guard item.id.clock < id.clock, !item.isGC else { return item }
        let right = split(item, at: id.clock - item.id.clock)
        store[id.client]?.insert(right, at: index + 1)
        return right
    }

    /// `getItemCleanEnd`: the item ending exactly at `id`, splitting if needed.
    private func cleanEnd(_ id: YID) throws -> YItem {
        guard let index = indexOf(client: id.client, clock: id.clock), let item = store[id.client]?[index] else {
            throw IntegrityError.missingStruct(id)
        }
        guard id.clock != item.id.clock + item.length - 1, !item.isGC else { return item }
        let right = split(item, at: id.clock - item.id.clock + 1)
        store[id.client]?.insert(right, at: index + 1)
        return item
    }

    /// `splitItem`: the right part becomes its own item after `item`.
    private func split(_ item: YItem, at offset: Int) -> YItem {
        let (leftContent, rightContent) = item.content.split(at: offset)
        let right = YItem(
            id: YID(client: item.id.client, clock: item.id.clock + offset),
            origin: YID(client: item.id.client, clock: item.id.clock + offset - 1), rightOrigin: item.rightOrigin,
            parent: item.parent, parentSub: item.parentSub, content: rightContent)
        right.left = item
        right.right = item.right
        right.deleted = item.deleted
        item.right = right
        right.right?.left = right
        if let sub = right.parentSub, right.right == nil, let parent = right.parentType { parent.map[sub] = right }
        item.content = leftContent
        item.length = offset
        return right
    }

    private func root(_ name: String) -> YType {
        if let type = roots[name] { return type }
        let type = YType(kind: .root)
        roots[name] = type
        return type
    }

    // MARK: Reading

    /// The XML tree of a root fragment, as y-prosemirror binds it (`default` for Tiptap).
    public func xmlFragment(_ name: String) -> [YXmlNode] {
        guard let type = roots[name] else { return [] }
        return Self.xmlChildren(of: type)
    }

    /// The entries of a root map, such as the collaboration service's `meta`.
    public func map(_ name: String) -> [String: JSONValue] {
        roots[name]?.entries ?? [:]
    }

    private static func xmlChildren(of type: YType) -> [YXmlNode] {
        type.children.compactMap { item -> YXmlNode? in
            guard case .type(let child) = item.content else { return nil }
            switch child.kind {
            case .xmlText, .text: return .text(textRuns(of: child))
            case .xmlElement(let name): return .element(name: name, attributes: child.entries, children: xmlChildren(of: child))
            default: return nil
            }
        }
    }

    /// `YText.toDelta`: runs of text with the formatting attributes in force.
    private static func textRuns(of type: YType) -> [YTextRun] {
        var runs: [YTextRun] = []
        var attributes: [String: JSONValue] = [:]
        var cursor = type.start
        while let item = cursor {
            cursor = item.right
            guard !item.deleted else { continue }
            switch item.content {
            case .format(let key, let value):
                if value == .null { attributes[key] = nil } else { attributes[key] = value }
            case .string(let units):
                if let last = runs.last, last.attributes == attributes, last.embed == nil {
                    runs[runs.count - 1].units += units
                } else {
                    runs.append(YTextRun(units: units, attributes: attributes))
                }
            case .embed(let value):
                runs.append(YTextRun(units: [], attributes: attributes, embed: value))
            default:
                break
            }
        }
        return runs
    }
}

extension YItem {
    /// `Item.delete`, without the transaction bookkeeping a reader has no use for.
    func markDeleted() {
        guard !deleted else { return }
        deleted = true
        guard case .type(let type) = content else { return }
        var cursor = type.start
        while let child = cursor {
            child.markDeleted()
            cursor = child.right
        }
        for child in type.map.values { child.markDeleted() }
    }
}

/// A node of a Yjs XML fragment.
public indirect enum YXmlNode: Equatable, Sendable {
    case element(name: String, attributes: [String: JSONValue], children: [YXmlNode])
    case text([YTextRun])
}

/// A run of text sharing the same formatting attributes (ProseMirror marks).
public struct YTextRun: Equatable, Sendable {
    var units: [UInt16]
    public var attributes: [String: JSONValue]
    public var embed: JSONValue?

    init(units: [UInt16], attributes: [String: JSONValue], embed: JSONValue? = nil) {
        self.units = units
        self.attributes = attributes
        self.embed = embed
    }

    public init(text: String, attributes: [String: JSONValue] = [:]) {
        self.init(units: Array(text.utf16), attributes: attributes)
    }

    public var text: String { String(decoding: units, as: UTF16.self) }
}
