struct CameraOption: Identifiable, Sendable {
    let id: String
    let name: String
    let isDeskView: Bool
}

struct CameraSelection: Sendable {
    private(set) var options: [CameraOption] = []
    private(set) var selectedID: String?

    // Read the inventory only after authorization, including for manual refreshes.
    mutating func updateIfAuthorized(
        _ authorized: Bool, manualID: String? = nil,
        inventory: () -> (devices: [CameraOption], defaultID: String?)
    ) -> Bool {
        guard authorized else { return false }
        let snapshot = inventory()
        update(devices: snapshot.devices, defaultID: snapshot.defaultID, manualID: manualID)
        return true
    }

    // Only an uncommitted selection may fall back to another camera.
    mutating func update(devices: [CameraOption], defaultID: String?, manualID: String? = nil) {
        options = devices
        if let manualID, !manualID.isEmpty {
            selectedID = manualID
        }
        if selectedID == nil {
            let automatic = devices.filter { !$0.isDeskView }
            selectedID = automatic.first { $0.id == defaultID }?.id ?? automatic.first?.id
        }
        if let selectedID, !devices.contains(where: { $0.id == selectedID }) {
            options.append(CameraOption(id: selectedID, name: "選択したカメラ（未接続）", isDeskView: false))
        }
    }

    func matchesInput(id: String?, isConnected: Bool) -> Bool {
        isConnected && selectedID != nil && selectedID == id
    }
}
