import UIKit
@_implementationOnly import FactoryKit
import SwiftUI
import LocalAuthentication

@MainActor
final class ValidationCoordinator {
  private let presentingViewController: UIViewController
  private let challengeType: ChallengeType
  private var navigationController: UINavigationController?
  
  init(presentingViewController: UIViewController, challengeType: ChallengeType) {
    self.presentingViewController = presentingViewController
    self.challengeType = challengeType
  }
  
  func start() async throws -> String {
    let createUseCase = Container.shared.createValidationSessionUseCase()
    let validationSession = try await createUseCase.execute(type: challengeType)
    
    guard let challenge = validationSession.challenges.first else {
      throw IDDigitalError.unknown(cause: nil)
    }
    
    let dummyVC = UIViewController()
    let navController = UINavigationController(rootViewController: dummyVC)
    self.navigationController = navController
    navController.isNavigationBarHidden = true
    navController.modalPresentationStyle = .fullScreen
    presentingViewController.present(navController, animated: true)
    
    do {
      switch challenge.type {
      case .pin:
        try await runPinChallenge(for: challenge)
      case .liveness:
        try await runLivenessChallenge(for: challenge)
      }

      dismissNavigationIfNeeded()
      return validationSession.id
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
  
  private func runPinChallenge(for challenge: Challenge) async throws {
    let executePinUseCase = Container.shared.executePinChallengeUseCase()
    let pinManager = Container.shared.pinDataStoreManager()
    
    let backendPinLastUpdated = try await executePinUseCase.execute(challengeId: challenge.id)
    let localLastBiometricUsage = await pinManager.getLastBiometricUsage()
    
    var pinRecentlyChanged = false
    if let backendDate = backendPinLastUpdated, let localDate = localLastBiometricUsage {
      pinRecentlyChanged = backendDate > localDate
    }
    
    let (_, _) = try await presentPinEntry(
      challengeId: challenge.id,
      shouldShowBiometricToggle: false,
      pinRecentlyChanged: pinRecentlyChanged
    )
    
    await pinManager.saveLastBiometricUsage()
  }
  
  private func presentPinEntry(challengeId: String, shouldShowBiometricToggle: Bool, pinRecentlyChanged: Bool) async throws -> (String, Bool) {
    let pinManager = Container.shared.pinDataStoreManager()
    let isBiometricEnabled = await pinManager.isBiometricPinEnabled()
    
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
        onBiometric: {
          self.runBiometricAuthentication(
            challengeId: challengeId,
            onSuccess: { pin in
              resumeOnce(.success((pin, false)), false)
            },
            onFailure: { error in
              resumeOnce(.failure(error), true)
            }
          )
        },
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
      navigationController?.setViewControllers([hostingController], animated: false)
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
      navigationController?.setViewControllers([hostingController], animated: false)
    }
  }
  
  private func runBiometricAuthentication(
    challengeId: String,
    onSuccess: @escaping @MainActor (String) -> Void,
    onFailure: @escaping @MainActor (IDDigitalError) -> Void
  ) {
    Task { @MainActor in
      let context = LAContext()
      var error: NSError?

      if context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) {
        let reason = "Usa tus datos biométricos para completar el PIN"
        do {
          let success = try await context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason)
          if success {
            let pinManager = Container.shared.pinDataStoreManager()
            if let pin = await pinManager.getDecryptedPin() {
              let validateUseCase = Container.shared.validatePinChallengeUseCase()
              try await validateUseCase.execute(challengeId: challengeId, pin: pin)
              
              await pinManager.saveLastBiometricUsage()
              onSuccess(pin)
            } else {
              onFailure(.unknown(cause: nil))
            }
          }
        } catch let sdkError as IDDigitalError {
          if sdkError.isTerminalChallengeError {
            onFailure(sdkError)
          }
          // Otherwise allow the user to fall back to manual PIN entry.
        } catch {
          // User cancelled Face ID / Touch ID; allow manual PIN entry.
        }
      }
    }
  }
}
