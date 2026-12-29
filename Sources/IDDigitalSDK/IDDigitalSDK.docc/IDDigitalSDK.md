# ``IDDigitalSDK``

Integra autenticación y asociación de dispositivos con ID Digital en aplicaciones iOS mediante ``IDDigitalClient``.

## Participantes

- **Integrador**: aplicación iOS que incorpora la SDK.
- **Usuario**: persona que resuelve la asociación o autenticación.
- **ID Digital**: servicio que crea las transacciones y valida los desafíos.

## Descripción general

El Integrador inicializa la instancia compartida una sola vez al iniciar la aplicación mediante
``IDDigitalClient/initialize(apiKey:environment:baseUrl:cognitoAppClientIdOverride:)``.
En el flujo MVP de 3 canales, la aplicación recibe un deep link same-device desde `/v2/sdk/authorize`,
extrae el identificador opaco de transacción con ``IDDigitalClient/parseAuthenticationLink(url:)``,
ejecuta la asociación o validación correspondiente y cierra la transacción mediante
``IDDigitalClient/completeTransaction(transactionId:validationSessionId:)``.

La SDK presenta su propia interfaz para los desafíos de PIN y prueba de vida. El
Integrador conserva la responsabilidad de recibir el deep link y abrir el `finishUrl`
devuelto por ID Digital para completar el inicio de sesión en Keycloak.

## Topics

### Configuración

- ``IDDigitalClient``
- ``IDDigitalClient/shared``
- ``IDDigitalClient/initialize(apiKey:environment:baseUrl:cognitoAppClientIdOverride:)``
- ``IDDigitalSDKEnvironment``

### Recepción de transacciones

- ``IDDigitalClient/parseAuthenticationLink(url:)``
- ``IDDigitalClient/startActiveTransactionPolling(intervalMs:onTransactionDetected:)``
- ``IDDigitalClient/stopActiveTransactionPolling()``

### Asociación

- ``IDDigitalClient/associate(from:transactionId:)``
- ``IDDigitalClient/associateViaQrScan(from:)``
- ``IDDigitalClient/isAssociated()``
- ``IDDigitalClient/getDeviceAssociation()``
- ``IDDigitalClient/removeAssociation()``
- ``DeviceAssociation``
- ``Document``

### Validación y cierre

- ``IDDigitalClient/createValidationSession(from:type:)``
- ``IDDigitalClient/validateViaQrScan(from:type:)``
- ``IDDigitalClient/completeTransaction(transactionId:validationSessionId:)``
- ``ChallengeType``

### Errores

- ``IDDigitalError``
