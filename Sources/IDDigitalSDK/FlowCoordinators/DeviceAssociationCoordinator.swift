import UIKit
@_implementationOnly import FactoryKit
import SwiftUI
import LocalAuthentication

@MainActor
final class DeviceAssociationCoordinator {
  private let presentingViewController: UIViewController
  private let transactionId: String
  private var navigationController: UINavigationController?
  
  init(presentingViewController: UIViewController, transactionId: String) {
    self.presentingViewController = presentingViewController
    self.transactionId = transactionId
  }
  
  func start() async throws -> (idToken: String, validationSessionId: String) {
    do {
      let validationSession = try await startDeviceAssociation()
      
      var pinResult: (pin: String, saveBiometrics: Bool)?
      
      for challenge in validationSession.challenges {
        switch challenge.type {
        case .pin:
          pinResult = try await runPinChallenge(for: challenge)
        case .liveness:
          try await runLivenessChallenge(for: challenge)
        }
      }
      
      let completeAssociationUseCase = Container.shared.completeDeviceAssociationUseCase()
      let newDeviceAssociation = try await completeAssociationUseCase.execute(id: validationSession.id)
      
      await IDDigitalClient.shared.removeAssociation()

      let storage = Container.shared.deviceAssociationStorage()
      await storage.save(association: newDeviceAssociation)
      
      if let result = pinResult, result.saveBiometrics {
        let pinManager = Container.shared.pinDataStoreManager()
        await pinManager.savePinAndBiometricPreference(pin: result.pin, isEnabled: true)
      }
      
      try await presentSuccess()
      dismissNavigationIfNeeded()
      
      // JWT from backend when the SDK client has an active secret; empty if omitted/null.
      return (idToken: newDeviceAssociation.idToken ?? "", validationSessionId: validationSession.id)
    } catch {
      dismissNavigationIfNeeded()
      throw error
    }
  }

  private func dismissNavigationIfNeeded() {
    guard let nav = navigationController else { return }
    navigationController = nil
    nav.dismiss(animated: true)
  }
  
  private func startDeviceAssociation() async throws -> ValidationSession {
    return try await withCheckedThrowingContinuation { continuation in
      var hasResumed = false
      let resumeOnce: @MainActor (Result<ValidationSession, Error>, Bool) -> Void = { result, dismiss in
        guard !hasResumed else { return }
        hasResumed = true
        if dismiss {
          self.dismissNavigationIfNeeded()
        }
        continuation.resume(with: result)
      }
      
      let instructionsView = DeviceAssociationInstructionsView(
        onStart: {
          Task { @MainActor in
            do {
              let createUseCase = Container.shared.createDeviceAssociationUseCase()
              let session = try await createUseCase.execute(transactionId: self.transactionId)
              resumeOnce(.success(session), false)
            } catch {
              resumeOnce(.failure(error), true)
            }
          }
        },
        onClose: {
          resumeOnce(.failure(IDDigitalError.userCancelled()), true)
        }
      )
      
      let hostingController = UIHostingController(rootView: instructionsView)
      
      let navController = UINavigationController(rootViewController: hostingController)
      navController.isNavigationBarHidden = true
      self.navigationController = navController
      navController.modalPresentationStyle = .fullScreen
      presentingViewController.present(navController, animated: true)
    }
  }
  
  private func runPinChallenge(for challenge: Challenge) async throws -> (String, Bool) {
    let executePinUseCase = Container.shared.executePinChallengeUseCase()
    let pinLastUpdated = try await executePinUseCase.execute(challengeId: challenge.id)
    
    return try await presentPinEntry(
      challengeId: challenge.id,
      shouldShowBiometricToggle: true,
      pinLastUpdated: pinLastUpdated
    )
    
  }
  
  private func presentPinEntry(challengeId: String, shouldShowBiometricToggle: Bool, pinLastUpdated: Date?) async throws -> (String, Bool) {
    let pinManager = Container.shared.pinDataStoreManager()
    let isBiometricEnabled = await pinManager.isBiometricPinEnabled()
    let pinRecentlyChanged = pinLastUpdated != nil
    
    return try await withCheckedThrowingContinuation { continuation in
      var hasResumed = false
      let resumeOnce: @MainActor (Result<(String, Bool), Error>, Bool) -> Void = { result, dismiss in
        guard !hasResumed else { return }
        hasResumed = true
        if dismiss {
          self.dismissNavigationIfNeeded()
        }
        continuation.resume(with: result)
      }

      let pinView = PinEntryView(
        challengeId: challengeId,
        onComplete: { pin, saveBiometrics in
          resumeOnce(.success((pin, saveBiometrics)), false)
        },
        onBiometric: { },
        onBack: {
          resumeOnce(.failure(IDDigitalError.userCancelled()), true)
        },
        onClose: {
          resumeOnce(.failure(IDDigitalError.userCancelled()), true)
        },
        onTooManyAttempts: {
          resumeOnce(.failure(IDDigitalError.tooManyAttempts), true)
        },
        onTerminalError: { error in
          resumeOnce(.failure(error), true)
        },
        shouldShowBiometricToggle: shouldShowBiometricToggle,
        isBiometricEnabled: isBiometricEnabled,
        pinRecentlyChanged: pinRecentlyChanged
      )
      
      let hostingController = UIHostingController(rootView: pinView)
      navigationController?.pushViewController(hostingController, animated: true)
    }
  }
  
  private func runLivenessChallenge(for challenge: Challenge) async throws {
    return try await withCheckedThrowingContinuation { continuation in
      var hasResumed = false
      let resumeOnce: @MainActor (Result<Void, Error>, Bool) -> Void = { result, dismiss in
        guard !hasResumed else { return }
        hasResumed = true
        if dismiss {
          self.dismissNavigationIfNeeded()
        }
        continuation.resume(with: result)
      }

      let livenessView = LivenessFlowView(
        challengeId: challenge.id,
        onComplete: {
          resumeOnce(.success(()), false)
        },
        onBack: {
          resumeOnce(.failure(IDDigitalError.userCancelled()), true)
        },
        onClose: {
          resumeOnce(.failure(IDDigitalError.userCancelled()), true)
        },
        onError: { error in
          resumeOnce(.failure(error), true)
        }
      )
      
      let hostingController = UIHostingController(rootView: livenessView)
      self.navigationController?.pushViewController(hostingController, animated: true)
    }
  }
  
  private func presentSuccess() async throws {
    return try await withCheckedThrowingContinuation { continuation in
      var hasResumed = false
      let successView = DeviceAssociationSuccessView() {
        guard !hasResumed else { return }
        hasResumed = true
        continuation.resume()
      }
      let hostingController = UIHostingController(rootView: successView)
      navigationController?.setViewControllers([hostingController], animated: true)
    }
  }
}
