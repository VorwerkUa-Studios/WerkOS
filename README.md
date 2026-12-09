# WerkOS

**WerkOS** — легкий, швидкий та захищений форк (overlay-дистрибутив) на базі **Void Linux (`glibc` + `runit` + `xbps`)**, створений для максимальної ігрової продуктивності, безпеки даних (LUKS2 + Btrfs + AppArmor + Secure Boot) та універсальної підтримки як нового, так і старого заліза.

---

## Ключові особливості

### 1. Архітектура Overlay XBPS + `void-mklive` (Варіант A)
- **100% сумісність із Void Linux:** базові пакети беруться з офіційних дзеркал Void, а власний overlay-репозиторій `WerkOS` перевизначає й додає оптимізоване ядро, системні твіки, ігровий стек, налаштування безпеки та десктоп-метапакети.
- **Універсальність для старого й нового CPU:** базовий образ збирається під стандартний `x86_64` (запускається на будь-якому 64-бітному ПК), тоді як `glibc`, `mesa`, `llvm` та мультимедіа-бібліотеки використовують runtime CPU dispatch (AVX2/AVX-512 на нових процесорах, SSE2 на старих).
- **Мінімальна вага:** `runit` замість важких сервіс-менеджерів, стиснення файлової системи `Btrfs (zstd:3)`, `ZRAM` замість swap-файлу.

### 2. Ігровий стек та чисте апстрім-ядро (`linux-werkos` 7.3.8)
- **100% чисте ядро `kernel.org` без сторонніх неаудованих патчів** (PGP/SHA256-перевірка офіційного апстріму).
- **`sched_ext` (`CONFIG_SCHED_CLASS_EXT`) + `scx-scheds` (`scx_lavd`)** — eBPF-планувальник для ігор та низької затримки (верифікований ядром без зміни коду C-планувальника).
- **Нативний `ntsync` (`CONFIG_NTSYNC`)** — вбудована у mainline Linux емуляція примітивів синхронізації Windows NT для прискорення Wine/Proton.
- **`PREEMPT_LAZY` + `PREEMPT_DYNAMIC` + 1000 Hz** + **MGLRU** + **ZRAM (`zstd`)**.
- **Gamescope**, **GameMode**, **MangoHud**, налаштування `sysctl` (`vm.max_map_count`, `split_lock_mitigate=0`) та оптимізовані I/O-планувальники для NVMe/SATA.

### 3. Безпека даних без поломки ігор
- **Повне шифрування диска (FDE):** **LUKS2 + Argon2id**, із вибором шифру залежно від CPU:
  - `aes-xts-plain64` (512-bit) при наявності апаратного AES-NI;
  - `xchacha12,aes-adiantum-plain64` (або ChaCha20) для старих процесорів без AES-NI.
- **Btrfs (`zstd:3`) поверх LUKS2:** підтоми `@`, `@home`, `@snapshots` та окремий `@games` із `nodatacow` (щоб великі ігрові файли не фрагментувалися).
- **Пам'ять без витоку секретів на диск:** `ZRAM` замість нешифрованого swap.
- **Мережа та ізоляція:** фаєрвол `nftables` (default-deny inbound), `dnscrypt-proxy` (DoH/DoT), **AppArmor + Landlock + Bubblewrap/Flatpak**, збалансований `sysctl`-hardening (не ламає Steam, Proton, Wine, Flatpak).
- **Опціональний Secure Boot (`sbctl`) та TPM2:** автоматичне підписування ядра/UKI при оновленні (зі збереженням ключів Microsoft Option ROM для сумісності з відеокартами та dual-boot Windows 11).

### 4. Універсальне графічне середовище: **Labwc (Wayland) + Openbox (X11)**
- **Labwc (Wayland за замовчуванням):** споживає ~15–20 МБ RAM, підтримує **VRR (FreeSync/G-Sync)**, **tearing** для мінімального input lag і працює навіть на старих інтегрованих GPU.
- **Openbox (X11 резерв):** спільна філософія конфігурації (`rc.xml`), запасна сесія в один клік для старих карт NVIDIA (`390xx` / `470xx`) або legacy X11-програм.
- **Waybar + Fuzzel + Mako:** легка кастомна панель і лаунчер.

---

## Структура репозиторію

```text
WerkOS/
├── ARCHITECTURE.md            # Детальний опис технічних рішень
├── overlay/srcpkgs/           # Шаблони xbps-src для власного overlay-репозиторію
│   ├── linux-werkos/          # Чисте апстрім-ядро kernel.org + kconfig fragment
│   ├── scx-scheds/            # eBPF-планувальники sched_ext (scx_lavd, scx_bpfland)
│   ├── werkos-base/           # Базові системні залежності
│   ├── werkos-gaming/         # Ігровий стек (Mesa, Vulkan, Gamescope, Proton deps, scx)
│   ├── werkos-security/       # AppArmor, nftables, dnscrypt-proxy, sbctl, firejail
│   ├── werkos-desktop/        # Labwc (Wayland) + Openbox (X11) + Waybar + Fuzzel
│   └── werkos-configs/        # Системні конфіги, runit-сервіси, udev, sysctl, dracut
├── configs/                   # Конфігураційні файли ОС та робочого столу
├── installer/                 # Інтерактивний інсталятор LUKS2 + Btrfs + BIOS/UEFI
├── iso/                       # Скрипти збірки overlay-репо та live ISO (void-mklive)
├── scripts/                   # Утиліти оновлення ядра та перевірки репозиторію
└── .github/workflows/         # GitHub Actions CI для валідації та збірки ISO
```

---

## Швидкий старт (збірка на Linux / Void / WSL2)

> Для компіляції `.xbps`-пакетів та складання `.iso` потрібне Linux-середовище (Void Linux, Docker-контейнер Void або GitHub Actions runner).

1. **Оновити версію та SHA256 ядра (опціонально, для іншої версії kernel.org):**
   ```sh
   ./scripts/update-kernel.sh 7.3.8
   ```
2. **Зібрати overlay-пакети (`xbps-src`):**
   ```sh
   ./iso/build-overlay.sh
   ```
3. **Зібрати завантажувальний Live ISO (`void-mklive`):**
   ```sh
   sudo ./iso/build-iso.sh
   ```
4. **Перевірити всі скрипти й шаблони локально:**
   ```sh
   ./scripts/verify-repo.sh
   ```

Детальніше про кожен компонент дивіться в [ARCHITECTURE.md](ARCHITECTURE.md).
