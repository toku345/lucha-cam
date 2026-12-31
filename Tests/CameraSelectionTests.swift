import XCTest

final class CameraSelectionTests: XCTestCase {
    private let builtIn = CameraOption(id: "internal", name: "Internal", isDeskView: false)
    private let external = CameraOption(id: "external", name: "External", isDeskView: false)
    private let desk = CameraOption(id: "desk", name: "Desk View", isDeskView: true)

    func testDefaultWinsEvenWhenNotFirst() {
        var selection = CameraSelection()
        selection.update(devices: [builtIn, external], defaultID: external.id)
        XCTAssertEqual(selection.selectedID, external.id)
    }

    func testUnavailableOrDeskDefaultFallsBackToFirstOrdinaryCamera() {
        for defaultID in [nil, "missing", desk.id] {
            var selection = CameraSelection()
            selection.update(devices: [desk, builtIn, external], defaultID: defaultID)
            XCTAssertEqual(selection.selectedID, builtIn.id)
            XCTAssertEqual(selection.options.map(\.id), [desk.id, builtIn.id, external.id])
        }
    }

    func testDeskViewRequiresManualSelection() {
        var selection = CameraSelection()
        selection.update(devices: [desk], defaultID: desk.id)
        XCTAssertNil(selection.selectedID)
        XCTAssertEqual(selection.options.map(\.id), [desk.id])
        selection.update(devices: [desk], defaultID: nil, manualID: desk.id)
        selection.update(devices: [builtIn, desk], defaultID: builtIn.id)
        XCTAssertEqual(selection.selectedID, desk.id)
    }

    func testEmptyListAllowsLaterInitialSelection() {
        var selection = CameraSelection()
        selection.update(devices: [], defaultID: "missing")
        XCTAssertNil(selection.selectedID)
        XCTAssertTrue(selection.options.isEmpty)
        selection.update(devices: [external], defaultID: nil)
        XCTAssertEqual(selection.selectedID, external.id)
    }

    func testOnlyAuthorizedSnapshotDeterminesInitialChoice() {
        var selection = CameraSelection()
        XCTAssertFalse(selection.updateIfAuthorized(false) {
            XCTFail("Discovery must wait for permission")
            return ([builtIn], builtIn.id)
        })
        XCTAssertNil(selection.selectedID)
        XCTAssertTrue(selection.updateIfAuthorized(true) { ([builtIn, external], external.id) })
        XCTAssertEqual(selection.selectedID, external.id)
    }

    func testDisconnectedManualSelectionSurvivesRefreshAndReconnect() {
        var selection = CameraSelection()
        selection.update(devices: [builtIn, external], defaultID: builtIn.id)
        selection.update(devices: [builtIn, external], defaultID: builtIn.id, manualID: external.id)
        selection.update(devices: [builtIn], defaultID: builtIn.id)
        XCTAssertEqual(selection.selectedID, external.id)
        XCTAssertEqual(selection.options.last?.name, "選択したカメラ（未接続）")
        selection.update(devices: [builtIn, external], defaultID: builtIn.id)
        XCTAssertEqual(selection.selectedID, external.id)
        XCTAssertEqual(selection.options.map(\.name), [builtIn.name, external.name])
    }

    func testAutomaticChoiceIsRetainedEvenWithoutSuccessfulConfiguration() {
        var selection = CameraSelection()
        selection.update(devices: [external], defaultID: external.id)
        selection.update(devices: [builtIn], defaultID: builtIn.id)
        XCTAssertEqual(selection.selectedID, external.id)
        XCTAssertEqual(selection.options.map(\.id), [builtIn.id, external.id])
    }

    func testOnlyConnectedMatchingInputCanBeReused() {
        var selection = CameraSelection()
        selection.update(devices: [external], defaultID: external.id)
        XCTAssertFalse(selection.matchesInput(id: external.id, isConnected: false))
        XCTAssertFalse(selection.matchesInput(id: builtIn.id, isConnected: true))
        XCTAssertTrue(selection.matchesInput(id: external.id, isConnected: true))
    }
}
