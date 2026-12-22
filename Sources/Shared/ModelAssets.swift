import CryptoKit
import Foundation

enum ModelAssets {
    static let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("HT Logi/Models", isDirectory: true)

    static func verified(_ name: String, directory: URL = directory) throws -> URL {
        let file = directory.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: file.path) else {
            throw Failure(
                "Missing \(name). Run ./fetch-models.sh in the project folder, then reselect Logitech Detailed.")
        }
        let manifest = Bundle.main.resourceURL!.appendingPathComponent("models.txt")
        let rows = try String(contentsOf: manifest, encoding: .utf8).split(separator: "\n").map {
            $0.split(separator: " ")
        }
        let hash = SHA256.hash(data: try Data(contentsOf: file)).map { String(format: "%02x", $0) }.joined()
        guard rows.contains(where: { $0.count == 3 && $0[0] == name && $0[1] == hash }) else {
            throw Failure(
                "Unexpected contents of \(name). Move it out of the Models folder and run ./fetch-models.sh again."
            )
        }
        return file
    }
}
