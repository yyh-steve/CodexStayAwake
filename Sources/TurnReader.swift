import Foundation
import SQLite3

// Only read the desktop app's task index and the envelope of lifecycle events.
// Never access prompts, message bodies, auth state, model requests, or tool output fields.
private final class StatusDB {
    enum ReadError: Error { case unavailable }
    private let handle: OpaquePointer
    init(_ file: URL) throws {
        var db: OpaquePointer?
        guard sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK,
              let db else {
            if let db { sqlite3_close(db) }
            throw ReadError.unavailable
        }
        handle = db
        sqlite3_busy_timeout(db, 250)
        sqlite3_exec(db, "PRAGMA query_only=ON", nil, nil, nil)
        sqlite3_exec(db, "PRAGMA trusted_schema=OFF", nil, nil, nil)
    }
    deinit { sqlite3_close(handle) }
    func query(_ sql: String, each: (OpaquePointer) -> Void) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK,
              let s = statement else { throw ReadError.unavailable }
        defer { sqlite3_finalize(s) }
        while true {
            switch sqlite3_step(s) {
            case SQLITE_ROW: each(s)
            case SQLITE_DONE: return
            default: throw ReadError.unavailable
            }
        }
    }
    static func string(_ s: OpaquePointer, _ index: Int32) -> String {
        guard let value = sqlite3_column_text(s,index) else { return "" }
        return String(cString: value)
    }
}

struct TurnMark: Equatable {
    let turn: String
    let state: TurnStatus
    let when: Int64
    let start: Int64
}

private struct Envelope: Decodable {
    struct Event: Decodable {
        let type: String
        let turn_id: String?
        let thread_id: String?
        let started_at: Int64?
        let completed_at: Int64?
    }
    let timestamp: String
    let type: String
    let payload: Event
}

// This object is confined to a single sampler queue. Cache only file identity and state.
final class TurnReader {
    private let root: URL
    private let sessions: String
    private let date = ISO8601DateFormatter()
    private let decoder = JSONDecoder()
    private struct Stamp: Equatable {
        let inode: UInt64, size: Int64, sec: Int, nano: Int
    }
    private var cache: [String:(Stamp,TurnMark?)] = [:]
    init(root: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")) {
        self.root = root
        sessions = root.appendingPathComponent("sessions").resolvingSymlinksInPath().path + "/"
        date.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    func mark(in data: Data, thread: String) -> TurnMark? {
        // No partial terminal events. A writer can be between append and commit.
        guard data.last == 10 else { return nil }
        for line in data.split(separator: 10).reversed() {
            guard line.count <= 1_048_576 else { continue }
            let head = String(decoding: line.prefix(140), as: UTF8.self)
            guard head.contains("\"event_msg\""), !head.contains("\"token_count\""),
                  let e = try? decoder.decode(Envelope.self, from: Data(line)), e.type == "event_msg",
                  let id = e.payload.turn_id, !id.isEmpty,
                  e.payload.thread_id == nil || e.payload.thread_id == thread else { continue }
            let ts = Int64(date.date(from: e.timestamp)?.timeIntervalSince1970 ?? 0)
            let start = e.payload.started_at ?? 0
            let state: TurnStatus
            switch e.payload.type {
            case "task_complete":
                guard let end = e.payload.completed_at, end > 0, start > 0, end >= start else {
                    return TurnMark(turn: id,state: .uncertain,when: ts,start: start)
                }
                return TurnMark(turn: id,state: .completed,when: end,start: start)
            case "task_started", "item_started", "item_completed", "exec_command_begin",
                 "exec_command_end", "agent_message", "stream_error": state = .running
            case "turn_aborted", "task_aborted": state = .interrupted
            case "error", "task_failed": state = .failed
            case "request_user_input", "exec_approval_request", "apply_patch_approval_request": state = .waiting
            default: continue
            }
            return TurnMark(turn: id,state: state,when: max(ts,start),start: start)
        }
        return nil
    }

    private func fileMark(_ path: String, id: String) -> (TurnMark?, Int64) {
        guard !path.isEmpty else { return (nil,0) }
        let url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        guard url.path.hasPrefix(sessions), url.lastPathComponent.hasSuffix("-"+id+".jsonl") else { return (nil,0) }
        var attr = stat()
        guard lstat(url.path, &attr) == 0, (attr.st_mode & S_IFMT) == S_IFREG, attr.st_uid == getuid(), attr.st_size > 0
        else { return (nil,0) }
        let key = Stamp(inode: attr.st_ino, size: attr.st_size, sec: attr.st_mtimespec.tv_sec, nano: attr.st_mtimespec.tv_nsec)
        if let cached = cache[id], cached.0 == key { return (cached.1,Int64(key.sec)) }
        let fd = Darwin.open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        guard fd >= 0 else { return (nil,Int64(key.sec)) }
        let stream = FileHandle(fileDescriptor: fd,closeOnDealloc:true)
        defer { try? stream.close() }
        // Read a bounded tail, not a multi-hundred-megabyte session. If a terminal event
        // does not fit, the database must independently confirm that exact turn.
        var result: TurnMark?
        for bytes: Int64 in [65_536,1_048_576] {
            let offset = max(0,key.size - bytes)
            do {
                try stream.seek(toOffset: UInt64(offset))
                guard var data = try stream.read(upToCount: Int(key.size - offset)),
                      data.count == Int(key.size - offset), data.last == 10 else { return (nil,Int64(key.sec)) }
                if offset != 0, let index = data.firstIndex(of:10) { data = Data(data.dropFirst(index+1)) }
                result = mark(in:data,thread:id)
                if result != nil || offset == 0 { break }
            } catch { return (nil,Int64(key.sec)) }
        }
        cache[id] = (key,result)
        return (result,Int64(key.sec))
    }

    static func reconcile(history: TurnMark?, file: TurnMark?, modified: Int64, updated: Int64) -> TurnMark? {
        guard let a = history else { return file }
        guard let b = file else {
            if a.state == .completed && modified > a.when + 1 {
                return TurnMark(turn:a.turn,state:.uncertain,when:modified,start:a.start)
            }
            return a
        }
        if a.turn == b.turn {
            if a.state == .failed || a.state == .interrupted { return a }
            if b.state == .failed || b.state == .interrupted { return b }
            if b.state == .completed { return b }
            if a.state == .completed && a.when >= b.when { return a }
            return b
        }
        if a.start > b.when && a.start > 0 { return a }
        if b.when > a.when || b.start > a.when { return b }
        if b.state.active && updated >= a.when && modified >= a.when { return b }
        if a.state.active { return a }
        if a.when > b.when { return a }
        return TurnMark(turn:a.turn,state:.uncertain,when:max(a.when,b.when),start:a.start)
    }

    func read(keeping: Set<String> = [], includeHistory: Bool = false,
              epoch: Int64 = Int64(Date().timeIntervalSince1970)) throws -> [WatchedTurn] {
        let entries = try FileManager.default.contentsOfDirectory(atPath: root.path)
        func database(_ prefix: String) throws -> StatusDB {
            let candidates = entries.compactMap { s -> (Int,String)? in
                guard s.hasPrefix(prefix), s.hasSuffix(".sqlite"),
                      let n = Int(s.dropFirst(prefix.count).dropLast(7)) else { return nil }
                return (n,s)
            }
            guard let newest = candidates.max(by:{ $0.0 < $1.0 }) else { throw StatusDB.ReadError.unavailable }
            return try StatusDB(root.appendingPathComponent(newest.1))
        }
        let state = try database("state_")
        let history = try database("thread_history_")
        var indexed: [String:TurnMark] = [:]
        try history.query("""
        SELECT a.thread_id, a.turn_id, a.status, a.started_at, a.completed_at,
               a.error_json IS NOT NULL, a.final_agent_item_id IS NOT NULL
          FROM thread_turns a
         WHERE a.rollout_ordinal = (SELECT max(b.rollout_ordinal) FROM thread_turns b WHERE b.thread_id = a.thread_id)
        """) { s in
            let thread = StatusDB.string(s,0), run = StatusDB.string(s,1)
            let status = StatusDB.string(s,2), start = sqlite3_column_int64(s,3), end = sqlite3_column_int64(s,4)
            let failed = sqlite3_column_int(s,5) != 0
            let phase: TurnStatus
            switch status {
            case "completed" where failed: phase = .failed
            case "completed" where start > 0 && end >= start && sqlite3_column_int(s,6) != 0: phase = .completed
            case "inProgress", "running": phase = .running
            case "waitingForInput", "waitingForApproval": phase = .waiting
            case "interrupted", "cancelled", "aborted": phase = .interrupted
            case "failed": phase = .failed
            default: phase = .uncertain
            }
            indexed[thread] = TurnMark(turn:run,state:phase,when:max(start,end),start:start)
        }
        var meta = [(String,String,String,Int64)]()
        try state.query("""
           SELECT id, rollout_path, substr(COALESCE(name,''),1,60), updated_at
             FROM threads WHERE archived = 0 AND thread_source = 'user' ORDER BY updated_at_ms DESC
        """) { s in
            meta.append((StatusDB.string(s,0),StatusDB.string(s,1),StatusDB.string(s,2),sqlite3_column_int64(s,3)))
        }
        var visible = [WatchedTurn]()
        for (index, entry) in meta.enumerated() {
            let (id, path, label, updated) = entry
            guard UUID(uuidString:id) != nil else { continue }
            let db = indexed[id]
            let pinned = keeping.contains(id)
            let recent = pinned || index < 12 || db?.state.active == true || updated >= epoch - 24*3600
            // The picker can show older verified completions from the index.
            // Don't open every old session on each refresh. A selected thread
            // is pinned and always goes through full reconciliation.
            guard recent || (includeHistory && db?.state == .completed) else { continue }
            let (file,modified) = recent ? fileMark(path,id:id) : (nil,Int64(0))
            let final = Self.reconcile(history:db,file:file,modified:modified,updated:updated)
            var phase = final?.state ?? .uncertain
            if phase.active && max(updated,modified) < epoch - 24*3600 { phase = .uncertain }
            if !pinned && phase == .uncertain && max(updated,modified) < epoch - 3600 { continue }
            let title = label.replacingOccurrences(of:"\n",with:" ").trimmingCharacters(in:.whitespacesAndNewlines)
            let display = title.isEmpty ? "Codex 对话 · " + String(id.suffix(5)) : title
            visible.append(WatchedTurn(id:id,turnID:final?.turn ?? "",name:display,status:phase,updated:updated))
        }
        let ids = Set(visible.map(\.id))
        cache = cache.filter { ids.contains($0.key) }
        return visible.sorted {
            if $0.status.active != $1.status.active { return $0.status.active }
            if keeping.contains($0.id) != keeping.contains($1.id) { return keeping.contains($0.id) }
            return $0.updated > $1.updated
        }
    }
}
