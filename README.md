# iOS Desk

Un escritorio con ventanas para usar el iPhone en un monitor por USB-C. El iPhone funciona como trackpad y teclado.

**Estado:** primera versión, probada en un iPhone real por USB-C directo y con un hub USB-C con HDMI.

## Qué incluye

- Navegador en modo escritorio, con varias ventanas
- Notas (se guardan solas en el iPhone)
- Archivos: importás PDF, imágenes, videos o texto desde el iPhone y los abrís en el monitor
- Ventanas que se mueven, se agrandan y se minimizan

## Instalar en el iPhone

La compilación publicada en **Releases** no está firmada. Se firma con tu Apple ID al instalarla desde una PC:

1. Descargá `ios-desk.ipa` desde Releases.
2. Instalala con [Sideloadly](https://sideloadly.io) o [AltStore](https://altstore.io) en Windows.
3. En el iPhone, activá **Ajustes > Privacidad y seguridad > Modo de desarrollador** y reiniciá.
4. En **Ajustes > General > VPN y gestión de dispositivos**, confiá en tu Apple ID.

Con un Apple ID gratuito la firma vence a los 7 días y hay que renovarla.

## Usar

Abrí la app y conectá el monitor. En el iPhone:

| Gesto | Acción |
| --- | --- |
| Un dedo | Mover el cursor |
| Toque | Clic |
| Dos dedos | Desplazar |
| Mantener y mover | Arrastrar ventanas o contenido |

El botón **Teclado** abre el teclado. También sirve uno Bluetooth.

### Mouse

Conectá el mouse por Bluetooth o al hub USB. Sirven el movimiento, el botón izquierdo (clic y arrastre) y la rueda. Arriba en el iPhone aparece **Mouse funcionando** cuando la app recibe el movimiento.

Que iOS le pase el mouse a la app depende del iPhone y de la versión de iOS. Si no responde, probá activar o desactivar **Ajustes > Accesibilidad > Tocar > AssistiveTouch**. Con AssistiveTouch, el mouse también puede actuar como un dedo sobre el trackpad de la app.

## Límites

- No puede mostrar otras apps instaladas: iOS no lo permite.
- Si bloqueás el iPhone o cambiás de app, el escritorio se pausa.
- Los clics en páginas web son simulados: pueden fallar en contenido incrustado de otro sitio, captchas, algunos inicios de sesión y videos protegidos.
- Todavía no admite clic derecho ni copiar y pegar.

## Compilar

Cada cambio en `main` compila la app con GitHub Actions y publica un Release. El proyecto de Xcode se genera desde `project.yml` con XcodeGen.
