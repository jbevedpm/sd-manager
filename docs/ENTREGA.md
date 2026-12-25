# Entregar SD Manager

Cómo se arma el instalador, cómo se instala en otra Mac y qué falta para que macOS lo abra sin
avisos.

## Armar el instalador

```bash
app/package.sh
```

Tarda unos dos minutos y deja en `app/build/dist/` un `.dmg` con la app para Apple Silicon e
Intel. Adentro van Python, ExifTool y el código fuente. La primera vez descarga Python y ExifTool
y compara cada archivo con el SHA-256 de `app/packaging/deps.env`: si no coincide, se detiene.

Antes de entregar una versión nueva, subí el número en `engine/muninn/__init__.py` y anotá los
cambios en `CHANGELOG.md`.

La app es universal: cada ejecutable trae su versión arm64 y su versión x86_64. `package.sh` los
revisa todos y se detiene si a alguno le falta una.

No fuerces la versión Intel en una Mac con Apple Silicon (`arch -x86_64` o `MUNINN_TEST_INTEL=1`):
macOS usa Rosetta y avisa que la app "includes a component that will not open in macOS 28". Ese
aviso es por la prueba, no por la app. La versión Intel se prueba en una Mac Intel.

## Instalar en otra Mac

Requiere macOS 14 o posterior. No hace falta instalar nada más.

1. Abrir el `.dmg` y arrastrar SD Manager a Aplicaciones.
2. Abrir la app desde Aplicaciones.
3. **Solo si el `.dmg` dice `not-notarized`:** macOS avisa que no puede verificar la app.
   Cerrar el aviso con "Listo" (no "Mover a la papelera"), ir a Ajustes del Sistema >
   Privacidad y seguridad, bajar hasta Seguridad y elegir "Abrir igualmente". Pide la contraseña
   de la Mac, y se hace una vez por cada versión instalada.
4. Cuando macOS pregunte por los discos extraíbles, permitirlo: sin eso la app no ve las tarjetas.

Una versión nueva se instala igual, reemplazando la anterior. El historial y los ajustes no están
en la app sino en `~/Imágenes/SD Manager`, y se conservan. Sin la firma de Apple, macOS puede
volver a pedir los permisos con cada versión.

## La firma de Apple

Con la firma y la notarización, el paso 3 desaparece. El script ya sabe hacerlo; faltan dos cosas
que solo puede sacar el titular de la cuenta de Apple.

1. **Cuenta del Apple Developer Program**, paga y anual: <https://developer.apple.com/programs/>.
2. **Certificado "Developer ID Application".** En Acceso a Llaveros: Asistente de Certificados >
   Solicitar un certificado de una autoridad de certificación, guardado en disco. Después, en
   <https://developer.apple.com/account/resources/certificates>, crear uno del tipo Developer ID
   Application con ese archivo, descargarlo y abrirlo. Para comprobarlo:
   ```bash
   security find-identity -v -p codesigning
   ```
3. **Perfil de notarización.** En <https://account.apple.com>, Inicio de sesión y seguridad, crear
   una contraseña para apps. Después, con tu Apple ID y el código de equipo del certificado:
   ```bash
   xcrun notarytool store-credentials muninn-notary --apple-id TU_APPLE_ID --team-id TU_EQUIPO
   ```
   La contraseña se escribe ahí mismo y queda en el llavero.
4. Guardar los cambios en un commit y volver a correr `app/package.sh`. Firma, manda la app a
   Apple, espera la respuesta y deja el `.dmg` sin `not-notarized` en el nombre.

## Licencia

SD Manager deriva de PTL Muninn y es GPL-3.0. Quien recibe la app tiene derecho al código, y por
eso viaja adentro: clic derecho en la app > Mostrar contenido del paquete > `Contents/Resources`,
el archivo que termina en `-source.zip`. No hay que quitar ese archivo, `LICENSE` ni
`NOTICE.md`.
