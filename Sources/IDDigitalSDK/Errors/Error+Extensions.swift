import Foundation

extension Error {
    /// Converts a generic Error into a specific IDDigitalError.
    func toIDDigitalError() -> IDDigitalError {
        if let idError = self as? IDDigitalError {
            return idError
        }
        
        let nsError = self as NSError
        switch nsError.domain {
        case NSURLErrorDomain:
            switch nsError.code {
            case NSURLErrorNotConnectedToInternet:
                return .noInternetConnection(cause: self)
            case NSURLErrorTimedOut:
                return .timeout(cause: self)
            case NSURLErrorCannotFindHost:
                return .unknownHost(cause: self)
            default:
                return .unknown(cause: self)
            }
        default:
            return .unknown(cause: self)
        }
    }
}

extension IDDigitalError {
    /// Errores terminales que deben abortar un desafío en curso en lugar de mostrarse
    /// como intento recuperable.
    var isTerminalChallengeError: Bool {
        switch self {
        case .tooManyAttempts,
             .noInternetConnection,
             .timeout,
             .unknownHost,
             .invalidApiKey,
             .deviceNotAssociated,
             .serviceUnavailable,
             .forbidden,
             .cameraPermissionDenied,
             .userCancelled:
            return true
        default:
            return false
        }
    }
}
