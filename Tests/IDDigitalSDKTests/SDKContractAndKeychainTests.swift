import Foundation
import XCTest
@testable import IDDigitalSDK

private actor MockAssociationStorage: DeviceAssociationStoring {
  var removeCallCount = 0

  func save(association: DeviceAssociation) async {}
  func get() async -> DeviceAssociation? { nil }
  func remove() async {
    removeCallCount += 1
  }
}

private actor MockDeviceIdentifierProvider: DeviceIdentifierProviding {
  var resetCallCount = 0

  func getDeviceFingerprint() async -> String { "mock-fingerprint" }
  func reset() async {
    resetCallCount += 1
  }
}

private actor MockPinDataStoreManager: PinDataStoreManaging {
  var clearAllCallCount = 0

  func savePinAndBiometricPreference(pin: String, isEnabled: Bool) async {}
  func isBiometricPinEnabled() async -> Bool { false }
  func getDecryptedPin() async -> String? { nil }
  func saveLastBiometricUsage() async {}
  func getLastBiometricUsage() async -> Date? { nil }
  func clearAll() async {
    clearAllCallCount += 1
  }
}

final class SDKContractAndKeychainTests: XCTestCase {
  func testMapHttpErrorMapsAllMvpBackendCodes() {
    func map(_ status: Int, _ json: String) -> IDDigitalError {
      DefaultNetworkClient.mapHttpError(statusCode: status, data: Data(json.utf8))
    }

    if case .invalidApiKey = map(403, #"{"code":"invalid-sdk-api-key","message":"Bad key"}"#) {
      // ok
    } else {
      XCTFail("Expected invalidApiKey")
    }

    if case .deviceNotAssociated = map(401, #"{"code":"invalid-device-association-token"}"#) {
      // ok
    } else {
      XCTFail("Expected deviceNotAssociated")
    }

    if case .invalidDocument = map(422, #"{"code":"invalid-identity-document","message":"Invalid"}"#) {
      // ok
    } else {
      XCTFail("Expected invalidDocument")
    }

    if case .transactionNotFound = map(404, #"{"code":"transaction-not-found"}"#) {
      // ok
    } else {
      XCTFail("Expected transactionNotFound")
    }

    if case .validationSessionNotFound = map(404, #"{"code":"validation-session-not-found"}"#) {
      // ok
    } else {
      XCTFail("Expected validationSessionNotFound")
    }

    if case .sessionHasUncompletedChallenges = map(400, #"{"code":"session-has-uncompleted-challenges"}"#) {
      // ok
    } else {
      XCTFail("Expected sessionHasUncompletedChallenges")
    }

    if case .forbidden = map(403, #"{"code":"forbidden"}"#) {
      // ok
    } else {
      XCTFail("Expected forbidden")
    }

    if case .invalidChallengeId = map(404, #"{"code":"challenge-not-found"}"#) {
      // ok
    } else {
      XCTFail("Expected invalidChallengeId for challenge-not-found")
    }

    if case .invalidChallengeId = map(422, #"{"code":"invalid-challenge"}"#) {
      // ok
    } else {
      XCTFail("Expected invalidChallengeId for invalid-challenge")
    }

    if case .tooManyAttempts = map(422, #"{"code":"too-many-attempts"}"#) {
      // ok
    } else {
      XCTFail("Expected tooManyAttempts")
    }

    if case .invalidPin = map(401, #"{"code":"invalid-pin"}"#) {
      // ok
    } else {
      XCTFail("Expected invalidPin")
    }

    if case .challengeValidationFailed = map(422, #"{"code":"liveness-failed"}"#) {
      // ok
    } else {
      XCTFail("Expected challengeValidationFailed for liveness-failed")
    }

    if case .unexpectedResponse(let status, _, _) = map(422, #"{"code":"invalid-challenge-type"}"#) {
      XCTAssertEqual(status, 422)
    } else {
      XCTFail("Expected unexpectedResponse for invalid-challenge-type")
    }

    if case .serviceUnavailable(let status, _, _) = map(503, #"{}"#) {
      XCTAssertEqual(status, 503)
    } else {
      XCTFail("Expected serviceUnavailable for 503")
    }
  }

  func testTerminalChallengeErrorClassification() {
    XCTAssertTrue(IDDigitalError.tooManyAttempts.isTerminalChallengeError)
    XCTAssertTrue(IDDigitalError.noInternetConnection().isTerminalChallengeError)
    XCTAssertTrue(IDDigitalError.invalidApiKey(reason: "bad").isTerminalChallengeError)
    XCTAssertTrue(IDDigitalError.deviceNotAssociated.isTerminalChallengeError)
    XCTAssertTrue(IDDigitalError.serviceUnavailable(statusCode: 502, responseBody: nil).isTerminalChallengeError)
    XCTAssertTrue(IDDigitalError.cameraPermissionDenied().isTerminalChallengeError)
    XCTAssertTrue(IDDigitalError.userCancelled().isTerminalChallengeError)

    XCTAssertFalse(IDDigitalError.invalidPin(reason: "wrong").isTerminalChallengeError)
    XCTAssertFalse(IDDigitalError.challengeValidationFailed().isTerminalChallengeError)
    XCTAssertFalse(IDDigitalError.badResponse(statusCode: 422, responseBody: nil).isTerminalChallengeError)
  }

  func testResetKeychainIfFreshInstallRunsOnlyOnFirstLaunch() async {
    let suiteName = "uy.com.abitab.iddigitalsdk.tests.\(UUID().uuidString)"
    guard let userDefaults = UserDefaults(suiteName: suiteName) else {
      XCTFail("Could not create isolated UserDefaults suite")
      return
    }
    defer { userDefaults.removePersistentDomain(forName: suiteName) }

    let storage = MockAssociationStorage()
    let identifierProvider = MockDeviceIdentifierProvider()
    let pinManager = MockPinDataStoreManager()

    await IDDigitalClient.resetKeychainIfFreshInstall(
      userDefaultsSuiteName: suiteName,
      associationStorage: storage,
      deviceIdentifierProvider: identifierProvider,
      pinDataStoreManager: pinManager
    )

    var removeCount = await storage.removeCallCount
    var resetCount = await identifierProvider.resetCallCount
    var clearCount = await pinManager.clearAllCallCount
    XCTAssertEqual(removeCount, 1)
    XCTAssertEqual(resetCount, 1)
    XCTAssertEqual(clearCount, 1)
    XCTAssertTrue(userDefaults.bool(forKey: IDDigitalClient.installSentinelKey))

    // Second invocation simulates subsequent normal app launch: must NOT purge Keychain.
    await IDDigitalClient.resetKeychainIfFreshInstall(
      userDefaultsSuiteName: suiteName,
      associationStorage: storage,
      deviceIdentifierProvider: identifierProvider,
      pinDataStoreManager: pinManager
    )

    removeCount = await storage.removeCallCount
    resetCount = await identifierProvider.resetCallCount
    clearCount = await pinManager.clearAllCallCount
    XCTAssertEqual(removeCount, 1)
    XCTAssertEqual(resetCount, 1)
    XCTAssertEqual(clearCount, 1)
  }
}
