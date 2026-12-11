// RAM một app đang chiếm, tính giống cột "Bộ nhớ" của Giám sát hoạt động:
// cộng cả các tiến trình phụ (Chrome/Brave Helper, trình hiển thị web…) mà app đó sinh ra / chịu trách nhiệm.

import Foundation
import Darwin

@_silgen_name("responsibility_get_pid_responsible_for_pid")
private func responsiblePid(_ pid: pid_t) -> pid_t

enum AppMemory {
    static func footprint(of root: pid_t) -> UInt64 {
        let n = proc_listallpids(nil, 0)
        guard n > 0 else { return phys(root) }
        var pids = [pid_t](repeating: 0, count: Int(n) + 64)
        let c = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        var children: [pid_t: [pid_t]] = [:]
        var include = Set<pid_t>([root])
        for p in pids.prefix(max(0, c)) where p > 0 {
            var info = proc_bsdshortinfo()
            if proc_pidinfo(p, PROC_PIDT_SHORTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdshortinfo>.size)) > 0 {
                children[pid_t(info.pbsi_ppid), default: []].append(p)
            }
            if p != root && responsiblePid(p) == root { include.insert(p) }
        }
        var stack = Array(include)                          // thêm tiến trình con, cháu…
        var visited = include
        while let p = stack.popLast() {
            for ch in children[p] ?? [] where visited.insert(ch).inserted { include.insert(ch); stack.append(ch) }
        }
        return include.reduce(0) { $0 + phys($1) }
    }

    static func phys(_ p: pid_t) -> UInt64 {
        var r = rusage_info_v4()
        let ok = withUnsafeMutablePointer(to: &r) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(p, RUSAGE_INFO_V4, $0) }
        }
        return ok == 0 ? r.ri_phys_footprint : 0
    }

    static func text(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .memory)
    }
}
