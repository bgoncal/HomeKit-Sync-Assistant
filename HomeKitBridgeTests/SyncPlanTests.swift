import XCTest
@testable import HomeKitBridge

final class SyncPlanTests: XCTestCase {
    func testBridgedAccessoryUsesSingleInteractiveServiceName() {
        let accessory = AccessorySummary(
            name: "Kitchen light",
            services: [
                ServiceSummary(
                    name: "Information",
                    type: "information",
                    isUserInteractive: false
                ),
                ServiceSummary(
                    name: "Sync-Test",
                    type: "lightbulb",
                    isUserInteractive: true
                )
            ]
        )

        XCTAssertEqual(accessory.nameForSync, "Sync-Test")
        XCTAssertEqual(accessory.nameSyncService?.type, "lightbulb")
        XCTAssertEqual(accessory.name, "Kitchen light")
    }

    func testMultipleInteractiveServicesKeepAccessoryName() {
        let accessory = AccessorySummary(
            name: "Double switch",
            services: [
                ServiceSummary(name: "Left", type: "switch", isUserInteractive: true),
                ServiceSummary(name: "Right", type: "switch", isUserInteractive: true)
            ]
        )

        XCTAssertNil(accessory.nameSyncService)
        XCTAssertEqual(accessory.nameForSync, "Double switch")
    }

    func testMissingServiceMetadataKeepsAccessoryName() {
        let accessory = AccessorySummary(
            name: "Sensor",
            services: [
                ServiceSummary(name: "Battery", type: "battery")
            ]
        )

        XCTAssertNil(accessory.nameSyncService)
        XCTAssertEqual(accessory.nameForSync, "Sensor")
    }

    func testAccessoryWithoutInteractiveServicesKeepsAccessoryName() {
        for services in [[], [ServiceSummary(name: "Information", type: "information", isUserInteractive: false)]] {
            let accessory = AccessorySummary(name: "Sensor", services: services)
            XCTAssertNil(accessory.nameSyncService)
            XCTAssertEqual(accessory.nameForSync, "Sensor")
        }
    }

    func testLegacyServiceSummaryDecodesWithoutInteractiveMetadata() throws {
        let data = Data(#"{"id":"service","name":"Old service name","type":"lightbulb","characteristics":[]}"#.utf8)
        let service = try JSONDecoder().decode(ServiceSummary.self, from: data)
        let accessory = AccessorySummary(name: "Accessory name", services: [service])

        XCTAssertNil(service.isUserInteractive)
        XCTAssertNil(accessory.nameSyncService)
        XCTAssertEqual(accessory.nameForSync, "Accessory name")
    }

    func testLegacyAccessoryRenameUndoStillDecodes() throws {
        let data = Data(#"{"renameAccessory":{"accessoryId":"accessory","name":"Old name","written":"New name"}}"#.utf8)
        XCTAssertEqual(
            try JSONDecoder().decode(UndoStep.self, from: data),
            .renameAccessory(accessoryId: "accessory", name: "Old name", written: "New name")
        )
    }

    func testNativeAccessoryKeepsAccessoryName() {
        let accessory = AccessorySummary(
            name: "Native light",
            isBridged: false,
            services: [
                ServiceSummary(
                    name: "Light service",
                    type: "lightbulb",
                    isUserInteractive: true
                )
            ]
        )

        XCTAssertNil(accessory.nameSyncService)
        XCTAssertEqual(accessory.nameForSync, "Native light")
    }

    func testServiceRenameUndoRoundTrip() throws {
        let step = UndoStep.renameService(
            accessoryId: "accessory",
            serviceId: "service",
            name: "Sync-Test",
            written: "Kitchen light"
        )

        let data = try JSONEncoder().encode(step)
        XCTAssertEqual(
            try JSONDecoder().decode(UndoStep.self, from: data),
            step
        )
    }

    func testNamePlanTargetsServiceWhenAccessoryNameAlreadyMatches() throws {
        let accessory = lightWithDistinctServiceName
        let change = try XCTUnwrap(SyncEngine.deviceNameChange(
            for: accessory,
            entityId: "light.kitchen",
            homeAssistantName: accessory.name,
            direction: .homeAssistantToAppleHome,
            homeName: "Home",
            serverName: "Server"
        ))

        XCTAssertEqual(change.action, .renameAccessory)
        XCTAssertEqual(change.accessoryId, accessory.id)
        XCTAssertEqual(change.nameServiceId, "light-service")
        XCTAssertEqual(change.newName, "Kitchen light")
    }

    func testReverseNamePlanWritesServiceNameToEntity() throws {
        let change = try XCTUnwrap(SyncEngine.deviceNameChange(
            for: lightWithDistinctServiceName,
            entityId: "light.kitchen",
            homeAssistantName: "Kitchen light",
            direction: .appleHomeToHomeAssistant,
            homeName: "Home",
            serverName: "Server"
        ))

        XCTAssertEqual(change.action, .renameAccessory)
        XCTAssertEqual(change.accessoryId, "light.kitchen")
        XCTAssertEqual(change.newName, "Sync-Test")
        XCTAssertNil(change.nameServiceId)
    }

    func testMatchingServiceNameProducesNoChangesInEitherDirection() {
        for direction in SyncDirection.allCases {
            XCTAssertNil(SyncEngine.deviceNameChange(
                for: lightWithDistinctServiceName,
                entityId: "light.kitchen",
                homeAssistantName: "Sync-Test",
                direction: direction,
                homeName: "Home",
                serverName: "Server"
            ), direction.rawValue)
        }
    }

    func testMultipleInteractiveServicesKeepAccessoryNameInPlans() throws {
        let accessory = AccessorySummary(
            id: "switch",
            name: "Double switch",
            services: [
                ServiceSummary(name: "Left", type: "switch", isUserInteractive: true),
                ServiceSummary(name: "Right", type: "switch", isUserInteractive: true)
            ]
        )

        for direction in SyncDirection.allCases {
            let change = try XCTUnwrap(SyncEngine.deviceNameChange(
                for: accessory,
                entityId: "switch.double",
                homeAssistantName: "Hall switch",
                direction: direction,
                homeName: "Home",
                serverName: "Server"
            ))

            XCTAssertNil(change.nameServiceId)
            XCTAssertEqual(change.accessoryId, direction == .homeAssistantToAppleHome ? accessory.id : "switch.double")
            XCTAssertEqual(change.newName, direction == .homeAssistantToAppleHome ? "Hall switch" : accessory.name)
        }
    }

    func testNameDifferencesCompareServiceName() throws {
        let accessory = lightWithDistinctServiceName
        let difference = try XCTUnwrap(SyncEngine.deviceNameDifference(
            for: accessory,
            homeAssistantName: accessory.name
        ))

        XCTAssertEqual(difference.id, accessory.id)
        XCTAssertEqual(difference.appleHomeValue, "Sync-Test")
        XCTAssertEqual(difference.homeAssistantValue, "Kitchen light")
        XCTAssertNil(SyncEngine.deviceNameDifference(for: accessory, homeAssistantName: "Sync-Test"))
    }

    private var lightWithDistinctServiceName: AccessorySummary {
        AccessorySummary(
            id: "kitchen-light",
            name: "Kitchen light",
            services: [
                ServiceSummary(id: "light-service", name: "Sync-Test", type: "lightbulb", isUserInteractive: true)
            ]
        )
    }

    /// Unticking a change in the preview must not move the plan to another pair.
    func testKeepingFiltersChangesAndKeepsThePair() {
        let plan = Fixtures.placementPreview
        let kept = plan.keeping { $0.action == .moveAccessory }

        XCTAssertEqual(kept.changes.map(\.action), [.moveAccessory])
        XCTAssertEqual(kept.id, plan.id)
        XCTAssertEqual(kept.homeId, plan.homeId)
        XCTAssertEqual(kept.serverId, plan.serverId)
        XCTAssertEqual(kept.operation, plan.operation)
    }

    /// The record is stored as JSON in UserDefaults; its shape is persisted API.
    func testUndoRecordRoundTripsThroughDefaults() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "SyncPlanTests"))
        defaults.removePersistentDomain(forName: "SyncPlanTests")

        SyncUndoRecord.save(Fixtures.lastSync, to: defaults)
        XCTAssertEqual(SyncUndoRecord.load(from: defaults), Fixtures.lastSync)

        SyncUndoRecord.save(nil, to: defaults)
        XCTAssertNil(SyncUndoRecord.load(from: defaults))
    }

    func testAnUndoExpiresAfterADay() {
        let record = Fixtures.lastSync
        XCTAssertFalse(record.isExpired(now: record.date.addingTimeInterval(60 * 60)))
        XCTAssertTrue(record.isExpired(now: record.date.addingTimeInterval(25 * 60 * 60)))
    }

    // MARK: Scenes

    func testBrightnessConvertsBetween255And100() {
        let action = SyncEngine.sceneAction(accessoryId: "a", homeAssistantState: ["state": "on", "brightness": 128])
        XCTAssertEqual(action, SceneAction(accessoryId: "a", isOn: true, brightness: 50))

        let state = SyncEngine.homeAssistantState(for: SceneAction(accessoryId: "a", isOn: true, brightness: 50), entityId: "light.kitchen")
        XCTAssertEqual(state["state"] as? String, "on")
        XCTAssertEqual(state["brightness"] as? Int, 128)
    }

    /// Only on and off mean the same thing on both sides; anything else stays behind.
    func testStatesThatAreNotOnOrOffAreLeftOut() {
        XCTAssertNil(SyncEngine.sceneAction(accessoryId: "a", homeAssistantState: ["state": "open"]))
        XCTAssertEqual(
            SyncEngine.sceneAction(accessoryId: "a", homeAssistantState: ["state": "off", "brightness": 200]),
            SceneAction(accessoryId: "a", isOn: false)
        )
    }

    func testSwitchesNeverGetABrightness() {
        let state = SyncEngine.homeAssistantState(for: SceneAction(accessoryId: "a", isOn: true, brightness: 80), entityId: "switch.fan")
        XCTAssertNil(state["brightness"])
    }

    /// Stored scheduled syncs name operations by raw value; new ones must not reuse old names.
    func testOperationRawValuesAreUniqueAndRoundTrip() {
        let raw = SyncOperation.allCases.map(\.rawValue)
        XCTAssertEqual(Set(raw).count, raw.count)
        for operation in SyncOperation.allCases {
            XCTAssertEqual(SyncOperation.operation(forStoredRawValue: operation.rawValue), operation)
            XCTAssertEqual(operation.inverted.inverted, operation)
            XCTAssertEqual(operation.direction.operation(for: operation.subject), operation)
        }
    }
}
