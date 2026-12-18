# Renovar el perfil del iPhone (7 días)

`Notas` firma con un *Personal Team* (`26FK2RH8F9`): el perfil vence **7 días** después de
emitido y, cuando vence, la app queda instalada pero se abre y se cierra al toque. Renovarlo es
recompilar con `-allowProvisioningUpdates` para que Apple emita una ventana nueva. El script
hace exactamente eso.

La instalación en el teléfono **no extiende nada**: mientras el perfil cacheado siga válido,
Xcode lo reutiliza y la fecha no se mueve. Por eso el script aparta el perfil cacheado antes de
compilar, y pide uno nuevo con `-allowProvisioningUpdates`.

Aparta, no borra: el perfil se copia a `.build-device/profiles-backup/` antes de salir del
camino. Si la compilación no consigue uno nuevo —cuenta faltante, Apple caída— el script lo
repone y compila otra vez con él, así el deploy sale igual y la app vive hasta la fecha que le
quedaba. Un run que no pudo firmar nunca te deja sin nada para compilar mañana.

No hay app de watch en este proyecto, así que el perfil que cuenta es solo el del teléfono;
no hay fecha de reloj que comparar.

## El DEVELOPER_DIR

En esta Mac Xcode está en `/Applications/Xcode.app` pero `xcode-select` apunta a
CommandLineTools, y `xcodebuild` se niega a correr con eso («requires Xcode, but active
developer directory is a CommandLineTools instance»). El script exporta
`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` antes de cada llamada, así funciona
también cuando lo lanza el LaunchAgent, que no lee ningún perfil de shell. Si Xcode viviera en
otro lado, el env var `NOTAS_DEVELOPER_DIR` lo reemplaza.

## Cuando estás en la compu: a mano

```bash
cd ~/Developer/notas-ios
tools/refresh-signing.sh --force
```

Eso descarta el perfil cacheado, recompila para el iPhone emparejado (`-destination
id=<UDID>`), instala y relanza la app. Es el comando que buscás cuando pasás por el proyecto.

Sin `--force` solo actúa si al perfil le quedan dos días o menos:

```bash
tools/refresh-signing.sh          # refresca solo si corresponde
tools/refresh-signing.sh --force  # refresca ahora
```

## Cuando no estás cerca: automático

Un LaunchAgent corre el script una vez por día a las **10:00**, y también al iniciar sesión
(`RunAtLoad`). El script decide solo si hay algo que hacer, así que correrlo seguido es barato y
alcanza a recuperar los días en que la Mac estuvo apagada.

Para instalarlo (o reinstalarlo después de editar el plist):

```bash
cp tools/com.hilary.notas.refresh.plist ~/Library/LaunchAgents/
launchctl bootout gui/$(id -u)/com.hilary.notas.refresh 2>/dev/null
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.hilary.notas.refresh.plist
launchctl enable gui/$(id -u)/com.hilary.notas.refresh
```

Verificar que quedó cargado y a qué hora dispara:

```bash
launchctl print gui/$(id -u)/com.hilary.notas.refresh | grep -A4 calendarinterval
```

Condiciones para que funcione sin vos: la Mac tiene que estar **despierta** y en la misma red que
el iPhone, y el iPhone **desbloqueado**. Si el install falla, el script no anota éxito y lo
reintenta al día siguiente.

## Si falta la cuenta de Apple ID

El perfil de 7 días no lo inventa Xcode: lo emite Apple a pedido de la cuenta configurada en
**Xcode → Settings → Accounts**. El certificado de firma vive aparte (en la keychain) y puede
seguir válido mientras la cuenta ya no está, así que el síntoma es confuso: todo parece en orden
y el build falla igual.

Cuando eso pasa, la alerta del teléfono lo dice con esas palabras en vez de `the build failed`:

```
No se pudo re-firmar: Xcode has no Apple ID account: add it in Xcode > Settings > Accounts,
then rerun this script (waiting will not fix it)
```

No se arregla solo: mientras la cuenta falte, el script no consigue perfiles nuevos y lo dice
todos los días. Lo que **no** hace es dejarte peor: repone el perfil que había apartado,
reinstala con él y avisa que no pudo renovar.

```
Notas: sigue firmada hasta 2026-12-05 15:48, pero no pude renovar.
Agregá la cuenta en Xcode > Settings > Accounts y corré tools/refresh-signing.sh --force.
```

Ese run sale con código 1 a propósito: instaló, pero no extendió nada, así que el día siguiente
vuelve a intentar en vez de dar la semana por cerrada. Si el perfil cacheado ya venció, no hay
nada que reponer y el mensaje es el de arriba, el que nombra la cuenta.

La salida es manual (pide la contraseña y el 2FA de tu Apple ID):

1. Xcode → **Settings → Accounts** → agregar el Apple ID.
2. Verificar que aparezca el **Personal Team** con el team ID `26FK2RH8F9`.
3. Cerrar Xcode y correr `tools/refresh-signing.sh --force`.

Si la cuenta está y el build igual falla con `No profiles for 'dev.hilary.notas'`, el problema
es el team seleccionado, no el perfil: mirá que el target apunte al Personal Team correcto.

## Estado

```bash
tail -3 .build-device/logs/refresh.log           # qué hizo la última corrida
cat .build-device/refresh-state                  # <epoch de vencimiento> <UDID>
tail -20 .build-device/logs/refresh-install.log  # si el install falló
ls .build-device/profiles-backup                 # el perfil apartado, por si hay que reponerlo
```

`refresh-state` registra lo que llegó al *dispositivo*, nunca lo que se compiló: un fallo de
install no queda como éxito.

## Ajustes (env vars)

Todas las variables del script llevan el prefijo `NOTAS_`: `NOTAS_DERIVED` (carpeta de estado,
por defecto `.build-device/`), `NOTAS_NOTIFY_CONF` (el `notify.conf` de las alertas), `NOTAS_UDID`
(fija el iPhone), `NOTAS_INSTALL_ATTEMPTS` y `NOTAS_INSTALL_SPACING` (reintentos del install),
`NOTAS_NTFY_TOPIC` / `NOTAS_NTFY_SERVER` / `NOTAS_IMESSAGE_TO` (destinos de la alerta) y los
binarios reemplazables (`NOTAS_XCODEBUILD`, `NOTAS_XCRUN`, `NOTAS_SECURITY`, `NOTAS_OSASCRIPT`,
`NOTAS_CURL`), que son los que usan los tests para correr en un sandbox.
