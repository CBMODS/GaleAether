# Instalación de GaleAether (AnyKernel3)

> Estado: compilación y validación estática automatizadas. La instalación en hardware
> **no está validada** por CI. Un fallo de arranque puede dejar el equipo en bootloop;
> ten siempre una copia de seguridad de `boot`, `vendor_boot` y `dtbo` (o del firmware
> completo de tu ROM) antes de flashear.

## Qué contiene el ZIP

`GaleAether-6.6.143-gale-AnyKernel3.zip` es un paquete **solo kernel**:

- `Image.gz` de GaleAether (KernelSU Next + SSG + perfil ZRAM).
- Instalador AnyKernel3 (`anykernel.sh`, `tools/`, `META-INF/`, `LICENSE`).
- Comprueba dispositivo `gale` / `gust` / `gale_p` / `gust_p` y que el ROM actual use
  kernel 6.6.
- Flashea **solo la partición `boot` de la ranura activa** (`is_slot_device=auto`) y
  conserva el ramdisk/dtb existentes.
- **No incluye ni flashea módulos**, `vendor_boot`, `vendor_dlkm`, `system_dlkm` ni
  `dtbo`. No hace falta compilar ni meter todos los `.ko` en el ZIP para tener el kernel;
  el target MGK los compila como efecto colateral, pero el ZIP solo lleva `Image.gz`.

## Requisitos

- Bootloader desbloqueado (`ro.boot.flash.locked=0`). Si tu equipo muestra
  `ro.boot.flash.locked=1`, primero hay que desbloquear el bootloader (borra datos) y
  seguir las instrucciones de tu ROM; no intentes flashear en estado bloqueado.
- ROM base Android 15–17 con kernel 6.6 (no 4.19).
- Copia de seguridad de las particiones de arranque. Con root (por ejemplo KernelSU/Magisk)
  puedes guardar la ranura activa antes de instalar:

```sh
slot=$(getprop ro.boot.slot_suffix)
su -c "dd if=/dev/block/by-name/boot$slot of=/sdcard/boot-backup$slot.img"
su -c "dd if=/dev/block/by-name/vendor_boot$slot of=/sdcard/vendor_boot-backup$slot.img"
su -c "dd if=/dev/block/by-name/dtbo$slot of=/sdcard/dtbo-backup$slot.img"
```

Guarda también `boot`, `vendor_boot` y `dtbo` originales de tu ROM/firmware para
restaurar por fastboot o recovery si algo falla.

## Opción A: desde Android con Kernel Flasher (root)

1. Instala una app compatible con AnyKernel3, por ejemplo **Kernel Flasher**, y concede
   root (KernelSU Next / Magisk).
2. Copia `GaleAether-6.6.143-gale-AnyKernel3.zip` al teléfono.
3. En Kernel Flasher elige flashear un ZIP (AnyKernel3) y selecciona el archivo.
4. Confirma que el dispositivo detectado es `gale` y que el kernel actual es 6.6.
5. Reinicia al terminar.

## Opción B: desde recovery (TWRP/OrangeFox con soporte A/B)

1. Copia el ZIP a la memoria interna o sideload.
2. Entra en recovery y elige **Install / Apply update** → selecciona el ZIP.
3. El instalador detecta la ranura activa y escribe `boot`.
4. Reinicia en sistema.

Desde PC con recovery compatible con sideload:

```sh
adb sideload GaleAether-6.6.143-gale-AnyKernel3.zip
```

## Después de instalar

- Verifica el kernel en el sistema:

```sh
uname -r
# debe contener: 6.6.143...-GaleAether
```

- Instala la app oficial de **KernelSU Next** compatible con `v3.4.2` si quieres gestionar
  root/módulos. El perfil “Balanced” de KernelSU Next es una opción de la app, no un
  Kconfig del kernel.
- Si el equipo no arranca (pantalla negra, bootloop, táctil/pantalla sin funcionar):
  restaura el `boot` original por fastboot (con bootloader desbloqueado):

```sh
fastboot flash boot boot-backup_b.img
fastboot reboot
```

  Usa la ranura correcta (`boot_a`/`boot_b`) o deja que fastboot elija la activa según tu
  ROM. Si el problema son módulos que no cargan por diferencia de versión de kernel,
  restaurar el `boot` original devuelve el kernel stock; también puedes restaurar
  `vendor_boot`/`dtbo` si los modificaste.

## Nota sobre módulos

El kernel GaleAether usa `CONFIG_LOCALVERSION="-GaleAether"`, por lo que su cadena de
versión difiere del kernel stock. Los módulos `.ko` de tu ROM están compilados para el
kernel stock y pueden rechazarse por `vermagic`/versión. Este ZIP **no** reemplaza
módulos ni `vendor_boot`/`vendor_dlkm`/`system_dlkm`; si necesitas los módulos
compilados, están en `out/GaleAether/modules/` del artefacto de build, pero requieren
empaquetado/AVB correcto de las particiones correspondientes y no se incluyen aquí.

## Verificar el ZIP antes de flashear

```sh
sha256sum -c GaleAether-6.6.143-gale-AnyKernel3.zip.sha256
```
