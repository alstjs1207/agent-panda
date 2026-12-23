import Foundation

enum HUDChatSelection {
    static func latest(in processes: [AgentProcess]) -> AgentProcess? {
        processes.max { lhs, rhs in
            let left = activityDate(for: lhs)
            let right = activityDate(for: rhs)
            if left != right { return left < right }
            return lhs.id < rhs.id
        }
    }

    private static func activityDate(for process: AgentProcess) -> Date {
        if let date = process.sessionActivity.updatedAt { return date }
        guard process.isLinkedToLiveSession, let session = process.linkedSession else {
            return process.lastActiveAt
        }
        return max(process.lastActiveAt, session.modifiedAt)
    }
}

struct HUDVendorGroup: Identifiable, Equatable {
    let vendor: AgentVendor
    let procs: [AgentProcess]
    let selected: AgentProcess
    var id: AgentVendor { vendor }
}

enum HUDVendorSelection {
    static func select(processes: [AgentProcess], previousOrder: [AgentVendor] = [], now: Date = Date(), limit: Int = 3) -> [HUDVendorGroup] {
        guard limit > 0 else { return [] }
        let groups = Dictionary(grouping: processes, by: \.vendor).compactMap { vendor, procs -> HUDVendorGroup? in
            let working = procs.filter { $0.activityState.isLiveWork }
            let recentFinished = procs.filter {
                guard $0.activityState.isTerminal else { return false }
                let age = now.timeIntervalSince($0.sessionActivity.updatedAt ?? $0.lastActiveAt)
                return age >= -5 && age <= 30
            }
            let unknown = procs.filter { $0.activityState == .unknown }
            let eligible = !working.isEmpty ? working : (!recentFinished.isEmpty ? recentFinished : unknown)
            guard let selected = HUDChatSelection.latest(in: eligible) else { return nil }
            return HUDVendorGroup(vendor: vendor, procs: procs, selected: selected)
        }
        let defaults: [AgentVendor] = [.gemini, .codex, .claude]
        let ranked = groups.sorted { lhs, rhs in
            func rank(_ group: HUDVendorGroup) -> Int {
                group.selected.activityState.isLiveWork ? 0 : (group.selected.activityState.isTerminal ? 1 : 2)
            }
            if rank(lhs) != rank(rhs) { return rank(lhs) < rank(rhs) }
            let left = previousOrder.firstIndex(of: lhs.vendor)
            let right = previousOrder.firstIndex(of: rhs.vendor)
            if (left != nil) != (right != nil) { return left != nil }
            let ld = lhs.selected.sessionActivity.updatedAt ?? lhs.selected.lastActiveAt
            let rd = rhs.selected.sessionActivity.updatedAt ?? rhs.selected.lastActiveAt
            if ld != rd { return ld > rd }
            let li = defaults.firstIndex(of: lhs.vendor) ?? defaults.count
            let ri = defaults.firstIndex(of: rhs.vendor) ?? defaults.count
            if li != ri { return li < ri }
            return lhs.vendor.rawValue < rhs.vendor.rawValue
        }
        let chosen = Array(ranked.prefix(limit))
        var remaining = Dictionary(uniqueKeysWithValues: chosen.map { ($0.vendor, $0) })
        var slots = previousOrder.prefix(limit).map { remaining.removeValue(forKey: $0) }
        var additions = chosen.filter { remaining[$0.vendor] != nil }.makeIterator()
        for index in slots.indices where slots[index] == nil { slots[index] = additions.next() }
        var result = slots.compactMap { $0 }
        while result.count < limit, let addition = additions.next() { result.append(addition) }
        return result
    }
}
