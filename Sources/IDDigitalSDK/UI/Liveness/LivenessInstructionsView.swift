import SwiftUI
import AVFoundation

@MainActor
class CameraPermissionManager: ObservableObject {
  @Published var permissionGranted = false
  @Published var permissionDenied = false
  
  init() {
    checkPermission()
  }
  
  func checkPermission() {
    switch AVCaptureDevice.authorizationStatus(for: .video) {
    case .authorized:
      permissionGranted = true
      permissionDenied = false
    case .denied, .restricted:
      permissionGranted = false
      permissionDenied = true
    default:
      permissionGranted = false
      permissionDenied = false
    }
  }
  
  func requestPermission() {
    let status = AVCaptureDevice.authorizationStatus(for: .video)
    if status == .denied || status == .restricted {
      permissionGranted = false
      permissionDenied = true
      return
    }
    AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
      Task { @MainActor in
        self?.permissionGranted = granted
        self?.permissionDenied = !granted
      }
    }
  }
}

// MARK: - Main View
struct LivenessInstructionsScreen: View {
  // Use the real manager by default.
  @StateObject private var cameraManager = CameraPermissionManager()
  
  var onStart: () -> Void
  var onBack: () -> Void
  var onClose: () -> Void
  var onPermissionDenied: () -> Void = {}
  
  var body: some View {
    ZStack {
      Color.abitabBackground.ignoresSafeArea()
      
      VStack(spacing: 0) {
        CustomTopBar(onClose: {
          if cameraManager.permissionDenied {
            onPermissionDenied()
          } else {
            onClose()
          }
        })
        ScrollView {
          VStack(alignment: .leading, spacing: 0) {
            Text("Validá tu identidad")
              .font(.headlineLarge)
              .foregroundColor(.abitabOnSurface)
              .padding(.top, 16)
              .padding(.bottom, 32)
            
            Text("Para continuar, necesitamos validar tu identidad. Te pediremos que realices una validación facial.")
              .font(.bodyLarge)
              .foregroundColor(.abitabOnSurface)
              .padding(.bottom, 32)
            
            InstructionItem(number: "1", text: "Colocá tu rostro dentro del óvalo.", imageName: "LivenessInstructions")
            InstructionItem(number: "2", text: "Tu rostro debe estar descubierto.")
            InstructionItem(number: "3", text: "Ubicate en un lugar con buena luz.")
            
            Spacer(minLength: 32)
            
            WarningTextView()
            
            if cameraManager.permissionDenied {
              VStack(alignment: .leading, spacing: 8) {
                Text("Permiso de cámara denegado")
                  .font(.system(size: 15, weight: .semibold))
                  .foregroundColor(.red)
                Text("Necesitás habilitar el acceso a la cámara desde Configuración para completar la validación facial.")
                  .font(.system(size: 13))
                  .foregroundColor(.abitabOnSurface)
                HStack(spacing: 12) {
                  Button("Abrir Configuración") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                      UIApplication.shared.open(url)
                    }
                  }
                  .font(.system(size: 14, weight: .semibold))
                  .foregroundColor(.abitabPrimaryBlue)
                  
                  Button("Cancelar") {
                    onPermissionDenied()
                  }
                  .font(.system(size: 14, weight: .medium))
                  .foregroundColor(.red)
                }
              }
              .padding()
              .overlay(
                RoundedRectangle(cornerRadius: 8)
                  .stroke(Color.red.opacity(0.6), lineWidth: 1)
              )
              .padding(.top, 16)
            }
            
            HStack {
              Spacer()
              Button(action: handleStart) {
                Text("COMENZAR")
                  .font(.labelLarge)
                  .padding()
                  .frame(minWidth: 200)
                  .background(Color.abitabPrimaryBlue)
                  .foregroundColor(Color.abitabOnPrimary)
                  .cornerRadius(8)
              }
              Spacer()
            }
            .padding(.vertical, 48)
            
            
          }
          .padding(.horizontal, 24)
          
        }
        
        Spacer(minLength: 24)
        
        IDDigitalWatermark()
          .padding(.bottom, 8)
        
        
      }
    }
    .onChange(of: cameraManager.permissionGranted) { isGranted in
      if isGranted {
        onStart()
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
      cameraManager.checkPermission()
    }
  }
  
  private func handleStart() {
    cameraManager.checkPermission()
    if cameraManager.permissionGranted {
      onStart()
    } else if cameraManager.permissionDenied {
      onPermissionDenied()
    } else {
      cameraManager.requestPermission()
    }
  }
}

private struct InstructionItem: View {
  let number: String
  let text: String
  var imageName: String? = nil
  
  var body: some View {
    HStack(alignment: .top, spacing: 8) {
      ZStack {
        Circle()
          .fill(Color.abitabSurfaceContainer)
          .frame(width: 28, height: 28)
        Text(number)
          .font(.system(size: 14, weight: .medium))
          .foregroundColor(.abitabOnSurface)
      }
      
      VStack(alignment: .leading, spacing: 8) {
        Text(text)
          .font(.system(size: 17, weight: .medium))
          .foregroundColor(.abitabOnSurface)
        
        if let imageName = imageName {
          Image(imageName, bundle: .module)
            .resizable()
            .scaledToFit()
            .frame(width: 150)
            .padding(.top, 10)
        }
      }
    }
    .padding(.vertical, 8)
  }
}

private struct WarningTextView: View {
  private let warningColor = Color(light: UIColor(red: 0.73, green: 0.47, blue: 0.00, alpha: 1.00), // #B97700
                                   dark: UIColor(red: 0.84, green: 0.68, blue: 0.40, alpha: 1.00)) // #d5ad66
  
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        Image(systemName: "exclamationmark.triangle.fill")
          .foregroundColor(warningColor)
        Text("Advertencia de fotosensibilidad")
          .font(.system(size: 15, weight: .semibold))
          .foregroundColor(warningColor)
      }
      Text("El brillo de la pantalla va a subir a 100% temporalmente. La verificación muestra luces de colores. Tené precaución si sos fotosensible.")
        .font(.system(size: 13))
        .foregroundColor(warningColor)
    }
    .padding()
    .overlay(
      RoundedRectangle(cornerRadius: 8)
        .stroke(warningColor, lineWidth: 1)
    )
  }
}


struct LivenessInstructionsScreen_Previews: PreviewProvider {
  static var previews: some View {
    // The preview now works because it doesn't initialize the real CameraPermissionManager.
    NavigationView {
      LivenessInstructionsScreen(onStart: {}, onBack: {}, onClose: {})
    }
    .preferredColorScheme(.dark)
  }
}
