import Darwin
import Foundation

/// A lightweight wake-up hint while waiting for a new turn. Sources cannot start a
/// guard themselves. A read-only status scan must still confirm an actual task.
@MainActor final class IndexSignal {
    private var sources = [DispatchSourceFileSystemObject]()
    private var queued = false
    private var generation = 0

    func stop() {
        generation += 1
        for source in sources { source.cancel() }
        sources.removeAll()
        queued = false
    }

    func start(_ hint: @escaping @MainActor () -> Void) {
        guard sources.isEmpty else { return }
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
        let items = (try? FileManager.default.contentsOfDirectory(atPath:root.path)) ?? []
        let key = generation
        for name in items where name.range(of:#"^(state|thread_history)_[0-9]+\.sqlite-wal$"#,options:.regularExpression) != nil {
            let fd = Darwin.open(root.appendingPathComponent(name).path, O_EVTONLY | O_CLOEXEC | O_NOFOLLOW)
            guard fd >= 0 else { continue }
            var info = stat()
            guard fstat(fd,&info) == 0, info.st_uid == getuid(), (info.st_mode & S_IFMT) == S_IFREG else {
                Darwin.close(fd)
                continue
            }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor:fd,eventMask:[.write,.extend,.rename,.delete],queue:.main)
            source.setEventHandler { [weak self,weak source] in
                guard let self, self.generation == key, let source else { return }
                if !source.data.intersection([.delete,.rename]).isEmpty {
                    self.stop()
                    hint()
                    return
                }
                guard !self.queued else { return }
                self.queued = true
                DispatchQueue.main.asyncAfter(deadline:.now()+0.35) { [weak self] in
                    guard let self, self.generation == key else { return }
                    self.queued = false
                    hint()
                }
            }
            source.setCancelHandler { Darwin.close(fd) }
            sources.append(source)
            source.resume()
        }
    }
}
