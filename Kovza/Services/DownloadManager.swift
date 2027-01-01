import Foundation

/// تنزيلات كوفزا: تنزيل حقيقي بـ URLSession لملفات المصادر المرخّصة
/// أو مكتبة المستخدم الخاصة، مع تقدّم وإيقاف وحذف وتشغيل دون اتصال.
@MainActor
final class DownloadManager: NSObject, ObservableObject {
    @Published private(set) var records: [DownloadRecord] = []

    private var tasks: [String: URLSessionDownloadTask] = [:]
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: "app.kovza.downloads")
        config.isDiscretionary = false
        config.sessionSendsLaunchEvents = true
        return URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }()
    private let defaults = UserDefaults.standard
    private let key = "kovza.downloads.v1"

    override init() {
        super.init()
        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode([DownloadRecord].self, from: data) {
            records = decoded
        }
        _ = session
    }

    var downloadsDirectory: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("KovzaDownloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func localURL(for record: DownloadRecord) -> URL {
        downloadsDirectory.appendingPathComponent(record.fileName)
    }

    func record(for itemId: String) -> DownloadRecord? {
        records.first { $0.itemId == itemId }
    }

    func start(item: MediaItem, source: StreamSource) {
        guard let url = source.url else { return }
        if let existing = record(for: item.id), existing.state == "done" { return }
        let ext = url.pathExtension.isEmpty ? "mp4" : url.pathExtension
        let record = DownloadRecord(id: UUID().uuidString, itemId: item.id,
                                    title: item.title,
                                    fileName: "\(item.id).\(ext)",
                                    state: "downloading")
        records.removeAll { $0.itemId == item.id }
        records.insert(record, at: 0)
        persist()
        let task = session.downloadTask(with: url)
        task.taskDescription = record.id
        tasks[record.id] = task
        task.resume()
    }

    func cancel(_ record: DownloadRecord) {
        tasks[record.id]?.cancel()
        tasks[record.id] = nil
        update(record.id) { $0.state = "failed"; $0.fraction = 0 }
    }

    func delete(_ record: DownloadRecord) {
        cancel(record)
        try? FileManager.default.removeItem(at: localURL(for: record))
        records.removeAll { $0.id == record.id }
        persist()
    }

    var totalSizeText: String {
        let bytes = records.reduce(Int64(0)) { $0 + $1.sizeBytes }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func update(_ id: String, _ change: (inout DownloadRecord) -> Void) {
        guard let i = records.firstIndex(where: { $0.id == id }) else { return }
        change(&records[i])
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(records) {
            defaults.set(data, forKey: key)
        }
    }
}

extension DownloadManager: URLSessionDownloadDelegate {
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                                didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                                totalBytesExpectedToWrite: Int64) {
        guard let id = downloadTask.taskDescription,
              totalBytesExpectedToWrite > 0 else { return }
        let fraction = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        Task { @MainActor in
            self.update(id) { $0.fraction = fraction; $0.sizeBytes = totalBytesWritten }
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                                didFinishDownloadingTo location: URL) {
        guard let id = downloadTask.taskDescription else { return }
        Task { @MainActor in
            guard let record = self.records.first(where: { $0.id == id }) else { return }
            let destination = self.localURL(for: record)
            try? FileManager.default.removeItem(at: destination)
            do {
                try FileManager.default.moveItem(at: location, to: destination)
                let size = (try? FileManager.default.attributesOfItem(atPath: destination.path)[.size] as? Int64) ?? 0
                self.update(id) { $0.state = "done"; $0.fraction = 1; $0.sizeBytes = size }
            } catch {
                self.update(id) { $0.state = "failed" }
            }
            self.tasks[id] = nil
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask,
                                didCompleteWithError error: Error?) {
        guard let error, let id = task.taskDescription,
              (error as NSError).code != NSURLErrorCancelled else { return }
        Task { @MainActor in
            self.update(id) { $0.state = "failed" }
            self.tasks[id] = nil
        }
    }
}
