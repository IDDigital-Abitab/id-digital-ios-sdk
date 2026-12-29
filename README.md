# id-digital-ios-sdk

SDK de Identidad Digital Abitab para iOS (`IDDigitalClient`, Swift Package Manager).

## Instalación

En Xcode: **File → Add Package Dependencies…** → URL del repositorio de distribución → producto `IDDigitalSDK`.

Requisito mínimo: **iOS 15+**.

## Inicialización

```swift
try await IDDigitalClient.shared.initialize(
  apiKey: "<api key del Integrador>",
  environment: .staging // o .production
)
```

La aplicación debe inyectar el ambiente y la API key correspondiente desde la configuración de cada build (`.xcconfig` / schemes). La misma versión de la SDK validada en staging se promueve a producción.

## Documentación

- **Guía de integración (MVP 3 canales):** disponible en el plano de control `id-2.0-workspace` bajo `docs/initiatives/mobile-sdk/contratos/cliente/` (`01-resumen-flujos.md`, `01-arquitectura-y-flujos.md` y `04-integracion-sdk.md`). En el alcance MVP, la SDK se invoca desde la misma aplicación móvil del integrador mediante deep link same-device (`/v2/sdk/authorize`).
- **Referencia de API Swift (DocC):** se genera desde los comentarios de la superficie pública de `IDDigitalClient`.

La generación local requiere macOS y Xcode 16 o posterior:

```shell
xcodebuild docbuild \
  -scheme IDDigitalSDK \
  -destination "generic/platform=iOS" \
  -derivedDataPath .build/docc-derived-data \
  CODE_SIGNING_ALLOWED=NO

DOCARCHIVE="$(find .build/docc-derived-data -type d -name 'IDDigitalSDK.doccarchive' | head -n 1)"

mkdir -p .build/docc/html

xcrun docc process-archive transform-for-static-hosting \
  "$DOCARCHIVE" \
  --output-path .build/docc/html
```

Para consultar el resultado en un navegador:

```shell
python3 -m http.server 8000 --directory .build/docc/html
```

La referencia queda disponible en `http://localhost:8000/documentation/iddigitalsdk`.

GitHub Actions ejecuta la misma generación en pull requests, `main` y tags. El resultado se descarga desde el workflow **API documentation**, en el artefacto `iddigital-ios-api-docs-<commit>`. El artefacto contiene `iddigital-ios-api-docs.tar.gz`; al extraerlo se obtiene el sitio estático:

```shell
mkdir -p docs-html
tar -xzf iddigital-ios-api-docs.tar.gz -C docs-html
python3 -m http.server 8000 --directory docs-html
```

## App de ejemplo

Ver [`Example/README.md`](Example/README.md). Demuestra el flujo MVP same-device (`/v2/sdk/authorize` + deep link + `completeTransaction`) con paridad respecto a la app de ejemplo Android.

Abrir `Example/IDDigitalSample.xcodeproj` en Xcode (requiere macOS y dispositivo físico para prueba de vida facial).
