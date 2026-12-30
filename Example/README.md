# App de ejemplo — SDK ID Digital (iOS)

Esta aplicación demuestra la integración de referencia de `IDDigitalClient` para el alcance **MVP de 3 canales** (documentado en `id-2.0-workspace/docs/initiatives/mobile-sdk/contratos/cliente/`): inicio de sesión desde la misma app móvil vía Keycloak (`/v2/sdk/authorize`) → deep link same-device (`iddigitalsample://sdkauth?transactionId=...`) → `IDDigitalClient.parseAuthenticationLink(url:)` → `associate(from:transactionId:)` o `createValidationSession(from:type:)` → `completeTransaction(transactionId:validationSessionId:)` → apertura de `finishUrl`.

El sample utiliza el bundle ID `uy.com.abitab.iddigital.sdk.sample` y conserva además herramientas internas para probar capacidades de fase posterior (push FCM/APNs cross-device y respaldo QR).

## Requisitos

- macOS con Xcode 16+
- Dispositivo iOS físico (la prueba de vida facial no es confiable en simulador)
- Cuenta Apple Developer (solo obligatoria para firma en dispositivo físico y pruebas opcionales de APNs)

## Configuración previa

1. **Secrets:** copiar [`IDDigitalSample/Config/Secrets.xcconfig.example`](IDDigitalSample/Config/Secrets.xcconfig.example) como `IDDigitalSample/Config/Secrets.xcconfig` (gitignored) y completar:

```xcconfig
SDK_ENVIRONMENT=STAGING
API_KEY=<api key del sdk.Client de prueba, entregado por ID Digital>
API_BASE_URL=<opcional, ver abajo>
KEYCLOAK_BASE_URL=https://bqm-keycloak-dev.alabamasolutions.com
KEYCLOAK_REALM=bqm-realm
KEYCLOAK_CLIENT_ID=<client_id habilitado en ese realm para esta app>
KEYCLOAK_REDIRECT_URI=iddigitalsample://auth
```

   El target utiliza `Secrets.xcconfig` como archivo de configuración; si no existe, la app informa `"Falta API_KEY en Secrets.xcconfig"`.

2. **Deep links registrados en `Info.plist`:** el esquema `iddigitalsample` cubre:
   - `iddigitalsample://auth` — retorno OIDC de Keycloak.
   - `iddigitalsample://sdkauth?transactionId=...` — deep link same-device del flujo MVP SDK (debe coincidir con `ios_deep_link_url` en Django Admin).
3. **Permiso de cámara:** `NSCameraUsageDescription` está declarado en [`Info.plist`](IDDigitalSample/Info.plist) (requisito obligatorio para prueba de vida).
4. **Firebase / Push (opcional, solo pruebas de fase posterior):** [`GoogleService-Info.plist`](IDDigitalSample/GoogleService-Info.plist) y capabilities de Push Notifications están configurados únicamente para pruebas internas de push cross-device.

- `SDK_ENVIRONMENT` acepta `STAGING` (valor por defecto si se omite) o `PRODUCTION`. Debe corresponder al ambiente de `API_KEY` y del Keycloak configurado.
- `API_BASE_URL` es un override opcional reservado para desarrollo interno (por ejemplo `http://<host>/api/v2/sdk` contra un entorno local; debe apuntar al mismo backend que Keycloak).

Al cambiar manualmente entre `STAGING` y `PRODUCTION` con el mismo bundle ID sin desinstalar, ejecutar `removeAssociation()` antes de probar. Si se desinstala y reinstala la app, la SDK purga automáticamente los ítems residuales de Keychain en el primer arranque tras `initialize()`.

## Cómo abrir y ejecutar

1. Abrir [`IDDigitalSample.xcodeproj`](IDDigitalSample.xcodeproj) en Xcode.
2. Seleccionar un dispositivo iOS físico como destino.
3. Configurar la firma del target con el Team de desarrollo correspondiente.
4. Ejecutar (`Run`). La SDK local se resuelve vía SPM desde `../Package.swift`.

## Flujo principal MVP (deep link same-device)

1. Confirmar en Django Admin que el `sdk.Client` de prueba tiene `ios_deep_link_url = iddigitalsample://sdkauth`, `app_name` y vínculo `ClientSDKFallback` con el `openid.Client` móvil.
2. En la app de ejemplo, seleccionar **Iniciar sesión con Keycloak** (`ASWebAuthenticationSession` / navegador embebido) hacia `/v2/sdk/authorize`.
3. Ingresar un documento con cuenta ID Digital activa. La SPA crea la transacción con `sameDeviceDeepLink=true` (omitiendo push) y dispara `iddigitalsample://sdkauth?transactionId=<token_opaco>`, procesado en [`DeepLink/DeepLinkHandler.swift`](IDDigitalSample/DeepLink/DeepLinkHandler.swift).
4. La app extrae el identificador con `IDDigitalClient.parseAuthenticationLink(url:)`, consulta `await IDDigitalClient.shared.isAssociated()` y ejecuta:
   - Primera vinculación: `associate(from:transactionId:)` (prueba de vida + validación del PIN de Identidad Digital).
   - Login recurrente: `createValidationSession(from:type:)` (prueba de vida o PIN según configuración).
5. Completada la validación, la app invoca `completeTransaction(transactionId:validationSessionId:)` y abre el `finishUrl` devuelto para retornar al navegador embebido y finalizar el login en Keycloak.

## Pruebas de capacidades de fase posterior (fuera del alcance MVP)

Las siguientes secciones del sample se conservan únicamente para pruebas internas de capacidades cross-device que **no forman parte del MVP aprobado**:

- **Push FCM/APNs cross-device (`Push/PushNotificationHandler.swift`):** permite probar notificaciones data-only contra un entorno de desarrollo con mock push y Firebase configurados (copiando el token FCM desde **Herramientas / debug**). También es posible resolver manualmente un `transactionId` en **Resolver verificación pendiente**.
- **Respaldo QR cross-device:** ante `sdk_push_failed=true` en una pantalla web de escritorio, la sección **Fallback QR cross-device** enruta según `isAssociated()` entre `associateViaQrScan(from:)` y `validateViaQrScan(from:type:)`, completando internamente la transacción sin abrir `finishUrl`.

## Sección "Herramientas / debug"

Expone los métodos de `IDDigitalClient` de forma aislada (`associate`, `associateViaQrScan`, `validateViaQrScan`, `isAssociated`, `getDeviceAssociation`, `removeAssociation`, `createValidationSession`, `completeTransaction`) para pruebas granulares sin pasar por Keycloak.

## Fuera de alcance

- Intercambio de tokens OIDC contra `/protocol/openid-connect/token` de Keycloak: la app solo dispara el login y muestra el resultado final del tramo web.
