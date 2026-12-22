# Mando TV para iPhone

Aplicación iOS en SwiftUI para controlar por wifi:

- **LG webOS**: conexión SSAP segura por el puerto 3001, con alternativa al 3000 en modelos antiguos. Incluye cruceta, OK, atrás, inicio, volumen, canales, reproducción, HDMI, apps, texto y encendido Wake-on-LAN si añades la MAC.
- **Fire TV / Fire TV Stick**: conexión ADB por el puerto 5555. Incluye cruceta, OK, atrás, inicio, volumen, reproducción, apps y texto.

Bluetooth no se usa porque iOS no permite que una app convierta el iPhone en un mando Bluetooth genérico para estas teles.

## Instalarla con un Mac

1. Descomprime el ZIP.
2. Abre `MandoTV.xcodeproj` con Xcode.
3. Conecta el iPhone al Mac y selecciónalo como destino.
4. En el proyecto, entra en **Signing & Capabilities** y elige tu Apple ID como equipo personal.
5. Si Xcode dice que el identificador ya está usado, cambia `com.miguel.mandotv` por otro, por ejemplo `com.tunombre.mandotv`.
6. Pulsa el botón **Run** (▶). La app quedará instalada en el iPhone.
7. La primera vez, iOS puede pedirte confiar en el desarrollador en **Ajustes → General → VPN y gestión de dispositivos**.

Con un Apple ID gratuito, la firma caduca a los 7 días y hay que volver a ejecutar la app desde Xcode para renovarla.

## Si no tienes Mac

El proyecto incluye una acción de GitHub (`.github/workflows/build-ipa.yml`) que compila un IPA sin firmar en un Mac de GitHub Actions:

1. Sube esta carpeta a un repositorio de GitHub.
2. Entra en **Actions → Crear IPA sin firmar → Run workflow**.
3. Descarga el artefacto `MandoTV-unsigned-ipa`.
4. Instálalo firmándolo con AltStore, SideStore o Sideloadly usando tu Apple ID.

Apple no permite instalar directamente un IPA sin firmar: siempre hace falta Xcode o una herramienta que lo firme con tu cuenta.

## Preparar la LG

1. Pon la LG y el iPhone en la misma wifi.
2. En la LG activa **LG Connect Apps**.
3. Para poder encenderla, activa **Encender con móvil / Turn on via Wi-Fi**.
4. Mira su IP y su MAC en **Ajustes → General → Red → Estado de la conexión wifi**.
5. Añade la LG en la app con esa IP y MAC.
6. Pulsa **Conectar** y acepta el aviso que salga en la tele.

## Preparar el Fire TV

1. Pon el Fire TV y el iPhone en la misma wifi.
2. Ve a **Ajustes → Mi Fire TV → Acerca de** y pulsa 7 veces sobre el nombre del dispositivo para mostrar las opciones de desarrollador.
3. En **Opciones de desarrollador**, activa **Depuración ADB**.
4. Mira la IP en **Ajustes → Mi Fire TV → Acerca de → Red**.
5. Añade el Fire TV en la app con esa IP.
6. Pulsa **Conectar** y acepta en pantalla **Permitir depuración USB**, marcando **Permitir siempre**.

Solo activa la depuración ADB en tu red doméstica de confianza.

## Notas

- Requiere iOS 16 o posterior.
- La app no usa cuentas ni servidores: habla directamente con la tele o el Fire TV en tu red local.
- Los accesos directos de apps dependen de que esa app esté instalada en el dispositivo.
- Si el Fire TV entra en reposo profundo y apaga la wifi, no podrá recibir órdenes hasta despertarlo con su mando físico.

<!-- Reintento de compilación IPA: 2026-12-22 -->
