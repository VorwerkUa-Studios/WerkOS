<div align="center">

<img src="assets/branding/werkos-wallpaper.jpg" alt="WerkOS Logo" width="140" />

# WerkOS

**Швидкий, легкий та захищений дистрибутив на базі Void Linux для ігор і щоденної роботи**

[![Validate WerkOS Repo](https://github.com/VorwerkUa-Studios/WerkOS/actions/workflows/ci-validate.yml/badge.svg)](https://github.com/VorwerkUa-Studios/WerkOS/actions/workflows/ci-validate.yml)
![Void Linux Base](https://img.shields.io/badge/Base-Void%20Linux%20(glibc%20%2B%20runit)-478061?style=flat)
![Kernel](https://img.shields.io/badge/Kernel-Linux%207.3.8%20Upstream-f5b027?style=flat)
![License](https://img.shields.io/badge/License-MIT-blue?style=flat)

</div>

---

## Про систему

**WerkOS** поєднує мінімалізм і швидкість **Void Linux (`glibc` + `runit` + `xbps`)** з готовим ігровим стеком, посиленим захистом даних та знайомим **Windows-подібним інтерфейсом** у темних тонах із золотисто-бурштиновим акцентом.

Система побудована як **overlay-репозиторій над офіційним Void Linux**: базові пакети беруться безпосередньо з перевірених дзеркал Void, а WerkOS додає оптимізоване чисте ядро, ігрові інструменти, конфігурації безпеки, інсталятор із шифруванням та фірмову оболонку робочого столу.

---

## Основні переваги

| Напрямок | Що реалізовано в WerkOS |
| :--- | :--- |
| **Чисте апстрім-ядро** | Linux **7.3.8** напряму з `kernel.org` (без сторонніх патчів ядра), `PREEMPT_LAZY`, `1000 Hz`, `ntsync`, `sched_ext` (`scx_lavd`), `MGLRU`, `TCP BBR`. |
| **Ігрова продуктивність** | `Gamescope`, `GameMode`, `MangoHud`, `Vulkan/Mesa`, `multilib`, `PipeWire` low-latency, `ZRAM (zstd)`, швидкі I/O-планувальники для NVMe/SSD/HDD. |
| **Шифрування та приватність** | Повне шифрування диска **LUKS2 (Argon2id)**, `Btrfs (zstd:3)` зі знімками (`werkos-snapshot`) і `@games (nodatacow)`, `nftables`, `dnscrypt-proxy`, рандомізація Wi-Fi MAC, `AppArmor + Landlock`, без core dumps. |
| **Універсальність заліза** | Сумісність зі старими й новими CPU (`x86_64` + автовибір шифру AES-NI / Adiantum), підтримка BIOS і UEFI, опціональний Secure Boot (`sbctl`), `earlyoom` від зависань. |
| **Легкий інтерфейс** | **Labwc (Wayland)** із підтримкою VRR/tearing + резервна сесія **Openbox (X11)** для старих GPU NVIDIA. Нижня панель у стилі Windows із кнопкою «Пуск», відкритими вікнами та треєм. |

---

## Детальніше про стек

### Ігрова оптимізація без зайвої ваги
- **Мінімум фонових процесів:** `runit` завантажує систему за секунди без важких демонів.
- **Продуктивність Wine / Proton:** нативний ядерний драйвер **`ntsync`**, `vm.max_map_count = 2147483642`, вимкнений `split_lock_mitigate`, високий ліміт відкритих файлів (`nofile = 1048576`) і планувальник **`scx_lavd`** через `sched_ext`.
- **Зручний запуск ігор:** команда `werkos-game <гра>` автоматично активує `GameMode` та `MangoHud`.

### Безпека даних без поломки ігор
- **Шифрування диска:** інсталятор автоматично визначає наявність апаратного AES-NI — на сучасних CPU використовується `aes-xts-plain64`, на старіших без AES-NI — `xchacha12,aes-adiantum-plain64`.
- **Пам'ять без витоку секретів:** замість дискового swap використовується стиснутий **ZRAM** у RAM, а збереження дампів пам'яті (`core dumps`) вимкнено.
- **Мережева приватність:** фаєрвол `nftables` блокує всі вхідні з'єднання за замовчуванням, DNS шифрується через `dnscrypt-proxy`, а `NetworkManager` рандомізує MAC-адресу Wi-Fi і не надсилає фонових перевірок.
- **Безпечне оновлення:** команда `sudo werkos-update` автоматично створює Btrfs-знімок системи в `/.snapshots` перед оновленням пакетів.

### Інтерфейс у стилі Windows (`WerkOS-Amber`)
- **Нижня панель (`Waybar` на Wayland / `tint2` на X11):** кнопка **«Пуск»** із логотипом WerkOS зліва, закріплені термінал і файловий менеджер (`pcmanfm-qt`), панель відкритих вікон, системний трей і годинник справа.
- **Звичні гарячі клавіші:**

| Комбінація | Дія |
| :--- | :--- |
| `Win + D` | Меню «Пуск» / пошук програм (`Fuzzel`) |
| `Win + Enter` | Відкрити термінал (`Foot`) |
| `Win + E` | Відкрити файловий менеджер |
| `Win + L` | Заблокувати екран |
| `Win + Стрілки` | Розгорнути / згорнути / прикріпити вікно зліва чи справа |
| `Alt + F4` або `Win + Q` | Закрити активне вікно |
| `Print` | Скріншот виділеної області в буфер обміну |

---

## Збірка та встановлення

> Для компіляції `.xbps`-пакетів і створення Live ISO потрібне Linux-середовище (Void Linux, Docker або GitHub Actions).

### 1. Збірка у хмарі (GitHub Actions)
Перейдіть у вкладку **Actions → Build WerkOS Overlay & Live ISO → Run workflow**, щоб зібрати overlay-пакети та готовий `.iso` образ.

### 2. Локальна збірка на Linux / Void
```sh
# 1. За бажанням оновити версію ядра з kernel.org
./scripts/update-kernel.sh 7.3.8

# 2. Зібрати кастомні пакети WerkOS (запускати від звичайного користувача)
./iso/build-overlay.sh

# 3. Зібрати завантажувальний Live ISO
sudo ./iso/build-iso.sh
```

### 3. Встановлення з Live ISO (100% офлайн або онлайн)
Запустіть інсталятор у Live-сесії командою:
```sh
sudo werkos-install
```
За замовчуванням інсталятор встановлює систему **повністю офлайн** із Live ISO (створює LUKS2 + Btrfs і розгортає готову систему без інтернету), а за бажанням доступний онлайн-режим завантаження свіжих пакетів через XBPS.

---

## Структура проєкту

```text
WerkOS/
├── assets/branding/           # Логотип та фірмові шпалери WerkOS
├── overlay/srcpkgs/           # Шаблони пакетів xbps-src (ядро, scx-scheds, метапакети)
├── configs/                   # Конфіги sysctl, nftables, dnscrypt-proxy, PipeWire, runit, тема робочого столу
├── installer/                 # Інтерактивний інсталятор (LUKS2 + Btrfs + BIOS/UEFI)
├── iso/                       # Скрипти складання overlay-репозиторію та Live ISO (void-mklive)
├── scripts/                   # Оновлення ядра та перевірка репозиторію
├── ARCHITECTURE.md            # Детальна технічна документація
└── .github/workflows/         # Автоматична валідація та збірка ISO
```
