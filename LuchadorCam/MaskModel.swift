import RealityKit
import SwiftUI

@MainActor
final class MaskModel: ObservableObject {
    @Published private(set) var entity: Entity?
    @Published private(set) var message: String?
    private var task: Task<Void, Never>?

    func setEnabled(_ enabled: Bool, bundle: Bundle = .main) {
        task?.cancel()
        task = nil
        entity = nil
        message = nil
        guard enabled else { return }
        message = "3Dマスクを読み込み中（PNG表示）"
        task = Task { [weak self] in
            do {
                guard let url = bundle.url(forResource: "plain-mask", withExtension: "usdz") else {
                    throw CocoaError(.fileNoSuchFile)
                }
                let model = try await Entity(contentsOf: url)
                guard !Task.isCancelled else { return }
                guard model.visualBounds(relativeTo: nil).extents.x > 0 else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                self?.entity = model
                self?.message = nil
            } catch {
                guard !Task.isCancelled else { return }
                self?.message = "3Dマスク読込失敗（PNG表示）。OFF → ON で再試行できます。"
                NSLog("3D mask load failed: %@", error.localizedDescription)
            }
        }
    }
}
