import SwiftUI
@_implementationOnly import FactoryKit

struct LivenessFlowView: View {
  let challengeId: String
  private let maxValidationAttempts = 3
  
  @State private var currentScreen: LivenessScreen = .instructions
  @State private var livenessSessionId: String? = nil
  @State private var validationAttempts = 0
  
  var onComplete: () -> Void
  var onBack: () -> Void
  var onClose: () -> Void
  var onError: (IDDigitalError) -> Void = { _ in }
  
  var body: some View {
    VStack {
      switch currentScreen {
      case .instructions:
        LivenessInstructionsScreen(
          onStart: {
            Task {
              do {
                let executeLivenessUseCase = Container.shared.executeLivenessChallengeUseCase()
                self.livenessSessionId = try await executeLivenessUseCase.execute(challengeId: self.challengeId)
                self.currentScreen = .detector
              } catch {
                self.handleLivenessFailure(error)
              }
            }
          },
          onBack: onBack,
          onClose: onClose,
          onPermissionDenied: {
            onError(.cameraPermissionDenied())
          }
        )
      case .detector:
        if let sessionId = livenessSessionId {
          LivenessDetectorView(
            sessionId: sessionId,
            onComplete: {
              self.currentScreen = .validating
            },
            onError: { error in
              if let idError = error as? IDDigitalError, case .userCancelled = idError {
                onError(idError)
                return
              }
              self.handleLivenessFailure(error)
            }
          )
        } else {
          ProgressView()
        }
      case .validating:
        LoadingView()
          .onAppear {
            Task {
              do {
                let validateLivenessUseCase = Container.shared.validateLivenessChallengeUseCase()
                _ = try await validateLivenessUseCase.execute(challengeId: self.challengeId)
                self.currentScreen = .completed
              } catch {
                self.handleLivenessFailure(error)
              }
            }
          }
      case .error:
        LivenessErrorScreen(
          onRetry: {
            self.livenessSessionId = nil
            self.currentScreen = .instructions
          },
          onClose: onClose
        )
      case .completed:
        LoadingView()
          .onAppear(perform: onComplete)
      }
    }
  }

  private func handleLivenessFailure(_ error: Error) {
    let sdkError = error.toIDDigitalError()
    if sdkError.isTerminalChallengeError {
      onError(sdkError)
      return
    }
    validationAttempts += 1
    if validationAttempts >= maxValidationAttempts {
      onError(.challengeValidationFailed(cause: sdkError))
    } else {
      self.currentScreen = .error
    }
  }
}

// Enum to represent the different screens in the liveness flow
enum LivenessScreen {
  case instructions
  case detector
  case validating
  case error
  case completed
}

