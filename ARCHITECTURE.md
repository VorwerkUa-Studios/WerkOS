# Архітектура WerkOS

Цей документ описує технічні рішення, компроміси та стек **WerkOS** — ігрового та захищеного overlay-дистрибутиву на базі **Void Linux (`glibc`)**.

---

## 1. Модель дистрибутиву: Overlay XBPS

Замість повного форку та перекомпіляції 15 000+ пакетів `void-packages`, WerkOS використовує **дворівневу модель репозиторіїв XBPS**:

1. **Пріоритет 1 — `werkos-repo` (локальний або віддалений overlay):**
   - `linux-werkos` (кастомне ядро + модулі + заголовки)
   - `werkos-configs` (системні політики, `sysctl`, `udev`, `nftables`, `zram`, `labwc`/`openbox`)
   - метапакети: `werkos-base`, `werkos-gaming`, `werkos-security`, `werkos-desktop`
2. **Пріоритет 2 — Офіційні дзеркала Void Linux (`current` + `nonfree` + `multilib`):**
   - Усі стандартні бібліотеки (`glibc`, `mesa`, `llvm`, утиліти GNU/POSIX, `runit`, `xorg`, `wayland`).

### Чому `x86_64` baseline, а не жорсткий `-march=x86-64-v3` у базовому ISO?
- Компіляція ядра чи `glibc` із `-march=x86-64-v3` (AVX2/FMA/BMI2) повністю блокує запуск на процесорах до ~2013–2015 року (Intel Sandy/Ivy Bridge, Core 2, AMD FX/Phenom — `SIGILL`).
- Натомість базовий WerkOS зберігає **бінарну сумісність із будь-яким `x86_64` CPU**, покладаючись на:
  - runtime CPU dispatch (IFUNC/hwcaps) у `glibc`, `mesa`, `llvm`, `ffmpeg`, `zlib-ng`;
  - оптимізації рівня ядра, пам'яті, I/O та планувальників задач, які дають основний приріст в іграх.

---

## 2. Ядро (`linux-werkos` — чистий апстрім `kernel.org`)

Задля безпеки ланцюга постачання (supply chain) WerkOS **не використовує сторонні патч-сети ядра** (на кшталт CachyOS). Ядро збирається виключно з перевірених архівів `cdn.kernel.org` із використанням офіційних функцій сучасного mainline-ядра:

Конфігураційний фрагмент [`overlay/srcpkgs/linux-werkos/files/werkos-gaming-security.config`](overlay/srcpkgs/linux-werkos/files/werkos-gaming-security.config) поєднує:

| Підсистема | Опція / Компонент | Призначення |
| :--- | :--- | :--- |
| **Планувальник CPU** | `CONFIG_SCHED_CLASS_EXT=y` + `CONFIG_DEBUG_INFO_BTF=y` + пакет `scx-scheds` (`scx_lavd`) | Чуйна поведінка десктопа та ігор через безпечні eBPF-планувальники, які проходять верифікатор ядра. |
| **Wine / Proton sync** | `CONFIG_NTSYNC=m` (mainline з 6.14+) | Нативна ядерна синхронізація Windows NT примітивів замість повільніших обхідних механізмів. |
| **Таймер та витіснення** | `CONFIG_PREEMPT_LAZY=y`, `CONFIG_PREEMPT_DYNAMIC=y`, `CONFIG_HZ_1000=y` | Низька затримка введення та аудіо/ігрових потоків без втрати throughput. |
| **Пам'ять** | `CONFIG_LRU_GEN=y` (MGLRU), `CONFIG_ZRAM=y`, `CONFIG_ZRAM_BACKEND_ZSTD=y` | Ефективне витіснення сторінок і швидкий стиснутий swap у RAM. |
| **Файлова система** | `CONFIG_BTRFS_FS=y`, `CONFIG_BTRFS_FS_POSIX_ACL=y` | Підтримка root-on-Btrfs із `zstd`-стисненням та снапшотами без зовнішніх модулів. |
| **Безпека LSM** | `CONFIG_SECURITY_APPARMOR=y`, `CONFIG_SECURITY_LANDLOCK=y`, `CONFIG_SECURITY_YAMA=y`, `CONFIG_SECURITY_LOCKDOWN_LSM=y` | Ізоляція програм, контроль `ptrace`, захист ядра без поломки Wine/Proton/Flatpak. |

---

## 3. Стратегія безпеки даних без поломки ігор

### Що часто ламає ігри в "hardened" дистрибутивах (і як WerkOS цього уникає)
1. **Заборона `user namespaces` (`kernel.unprivileged_userns_clone=0`)** → ламає Steam, Proton, Flatpak, Bubblewrap, Chromium. У WerkOS `userns` **залишається увімкненим**, а ізоляція реалізується через AppArmor/Bubblewrap.
2. **Глобальний `hardened_malloc`** → значно сповільнює деякі ігри й може спричиняти краші в Proton/Wine. Використовується лише точково для окремих сервісів або браузера за бажанням користувача.
3. **Занадто низький `vm.max_map_count`** → краші великих ігор у Proton (Star Citizen, Hogwarts Legacy, CS2 тощо). WerkOS виставляє `vm.max_map_count = 2147483642`.
4. **Нешифрований swap-розділ** → витік ключів і даних пам'яті на SSD. WerkOS використовує виключно **ZRAM у RAM**.

### Схема дисків інсталятора (LUKS2 + Btrfs)
```text
[Диск]
 ├── Партиція 1: EFI System Partition (FAT32, 512 MiB) [або BIOS Boot (2 MiB)]
 ├── Партиція 2: /boot (ext4, 1 GiB — швидкий старт без обмежень GRUB на Argon2id)
 └── Партиція 3: LUKS2 (Argon2id, PBKDF=argon2id)
      │  (CPU з AES-NI -> aes-xts-plain64 512-bit; без AES-NI -> xchacha12,aes-adiantum-plain64)
      └── Btrfs (mount: compress=zstd:3,noatime,space_cache=v2)
           ├── @          -> /
           ├── @home      -> /home
           ├── @games     -> /var/lib/games  (nodatacow для мінімальної фрагментації)
           ├── @snapshots -> /.snapshots
           └── @var_log   -> /var/log
```

### Secure Boot (`sbctl`) та TPM2
- **Універсальність:** на старому BIOS/MBR або UEFI без TPM2 система ставиться з класичною парольною фразою LUKS2.
- **Сучасний захист від підміни завантаження:** на UEFI з підтримкою Secure Boot інсталятор (або постінсталяційний крок) дозволяє налаштувати `sbctl`:
  - `sbctl create-keys`
  - `sbctl enroll-keys --microsoft` *(критично для збереження працездатності UEFI Option ROM відеокарт та dual-boot Windows 11)*
  - Автоматичне підписання ядра/UKI через хук `/etc/kernel.d/post-install/99-werkos-sbctl`.
- **Важливе застереження:** Secure Boot у Linux **не запускає** Windows-ексклюзивні kernel-античити (Riot Vanguard, EA AntiCheat, FACEIT), але захищає ваші дані від evil-maid атак та дозволяє тримати Secure Boot постійно ввімкненим при dual-boot із Windows 11.

---

## 4. Графічний стек: Labwc + Openbox

- **Основна сесія (Wayland): `Labwc` + `Waybar` + `Fuzzel` + `Mako`**
  - Мінімальне навантаження на CPU/GPU (~15–20 МБ RAM для композитора).
  - Підтримка adaptive sync (VRR), tearing (`wlr-tearing-control`) та змішаних частот моніторів.
  - Прозорий запуск ігор через `gamescope` за потреби (HDR, upscaling FSR/NIS, ізоляція роздільної здатності).
- **Резервна сесія (X11): `Openbox`**
  - Спільний стиль конфігурації (`rc.xml`) і низька вага.
  - Забезпечує стабільну роботу на старих відеокартах NVIDIA (`390xx` / `470xx`) та застарілому X11-софті.
  - `gamemode` автоматично вимикає/ставить на паузу X11-композитор (`picom`), щоб виключити додатковий input lag.
