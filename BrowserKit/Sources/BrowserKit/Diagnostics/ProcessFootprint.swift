import Darwin
import Foundation

/// A process's `phys_footprint`: what the kernel charges it, and the number
/// Activity Monitor's Memory column and `footprint(1)` show.
///
/// Two routes because there are two kinds of process. Luna's own is read
/// through Mach, which needs no permission. A WebContent process is another
/// pid, and `task_for_pid` on it needs an entitlement Luna does not have;
/// libproc's rusage reads any process of the same user, and Luna has no app
/// sandbox to stop it.
public enum ProcessFootprint {

    /// This process, in bytes. Nil only if the kernel refuses the call.
    public static func current() -> UInt64? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return info.phys_footprint
    }

    /// Another process of this user, in bytes. Nil for a pid with no process
    /// behind it, or one the kernel will not describe to us.
    public static func of(pid: pid_t) -> UInt64? {
        guard pid > 0 else { return nil }
        var info = rusage_info_v6()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V6, $0)
            }
        }
        guard result == 0 else { return nil }
        return info.ri_phys_footprint
    }
}
