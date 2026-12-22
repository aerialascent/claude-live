import Foundation

/// True when the Claude process pid has started a shell for exactly this command since asked.
/// Claude Code sends no event between an approval and the end of the command, so this is how the app can tell.
func isRunning(command: String, under pid: Int32, since asked: Double) -> Bool {
    guard pid > 1, !command.isEmpty else { return false }
    // The shell's arguments read: <setup> && eval '<command>' < /dev/null && pwd -P >| <file>
    // A heredoc gets no < /dev/null.
    let quoted = "&& eval '" + command.replacingOccurrences(of: "'", with: "'\"'\"'", options: .literal)
    // A command of 400 characters may have been cut, so only its start can be compared
    let ends = command.unicodeScalars.count >= 400 ? [""] : ["' < /dev/null && pwd -P >| ", "' && pwd -P >| "]
    let needles = ends.map { Data((quoted + $0).utf8) }

    var children = [pid_t](repeating: 0, count: 1024)
    let found = proc_listchildpids(pid, &children, Int32(children.count * MemoryLayout<pid_t>.stride))
    return children.prefix(max(0, Int(found))).contains { child in
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        // The start time is checked first, so arguments are only read for new processes
        guard proc_pidinfo(child, PROC_PIDTBSDINFO, 0, &info, size) == size,
              Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1e6 >= asked else { return false }
        let arguments = arguments(of: child)
        return needles.contains { arguments.range(of: $0) != nil }
    }
}

/// A process's arguments as one block of bytes, without the environment that follows them.
private func arguments(of pid: pid_t) -> Data {
    var name = [CTL_KERN, KERN_PROCARGS2, pid]
    var size = 1 << 20 // The system's limit. A smaller buffer can lose the start.
    let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: size, alignment: 4)
    defer { buffer.deallocate() }
    guard sysctl(&name, 3, buffer.baseAddress, &size, nil, 0) == 0, size > 4 else { return Data() }
    // The count, the program's path and some padding come before the first argument
    var left = buffer.load(as: Int32.self)
    let bytes = buffer[4..<size]
    guard let path = bytes.firstIndex(of: 0),
          let first = bytes[path...].firstIndex(where: { $0 != 0 }) else { return Data() }
    var end = first
    while left > 0, end < size {
        if bytes[end] == 0 { left -= 1 }
        end += 1
    }
    return Data(bytes[first..<end])
}
