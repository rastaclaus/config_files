# Сон и пробуждение (s2idle)

Платформа ambb не умеет S3 (`ACPI: PM: (supports S0 S4 S5)`), поэтому закрытие
крышки уходит в **s2idle** (Low-power S0 idle). Wi-Fi RTL8822CE переживает этот
переход не всегда: карта остаётся в D3hot, и `rtw88` не может вернуть её в D0.

## Симптом

После пробуждения сети нет, `nmcli` показывает `wlp1s0: disconnected` (или
`unavailable`), а в `dmesg`/journal:

```
rtw88_8822ce 0000:01:00.0: Unable to change power state from D3hot to D0, device inaccessible
rtw88_8822ce 0000:01:00.0: failed to poll offset=0x5 mask=0x2 value=0x0
rtw88_8822ce 0000:01:00.0: mac power on failed
rtw88_8822ce 0000:01:00.0: failed to power on mac
ieee80211 phy0: Hardware became unavailable upon resume
```

Дальше NetworkManager каждые ~13 с пытается поднять интерфейс, снова получает
`mac power on failed` и в итоге сдаётся («supplicant interface keeps failing»).
Перезагрузка модуля после пробуждения уже не помогает: config space карты
недоступен до полной перезагрузки.

## Причина

Драйверный `->resume` у `rtw88_pci` пытается включить MAC, но PCIe-устройство
осталось в D3hot и не отвечает. Параметры `rtw88_pci.disable_aspm=1`,
`disable_msi=1` и `pcie_aspm=off` это не лечат: на ambb ASPM уже выключен
(`disable_aspm=Y`), а ошибка воспроизводится. Проверено на ядре 7.3.7 и BIOS
`RBT_W042_V0.19` (12/26/2024).

## Решение: перезагрузка драйвера вокруг сна

`hosts/ambb/system-sleep/rtw88-reload` выгружает `rtw88_8822ce` перед сном и
загружает заново после пробуждения. Свежий probe сам включает карту, а
NetworkManager подключается к сохранённой сети без участия пользователя.

Установщик копирует хуки из `hosts/<host>/system-sleep/` в
`/usr/lib/systemd/system-sleep/` (systemd 262 читает только этот каталог) и
делает их исполняемыми:

```sh
./install/install.sh --host ambb --no-packages --no-links --no-shell
```

Шаг выполняется и с `--no-packages`: это системная настройка хоста, а не пакет.
Повторный прогон идемпотентен; отличающийся файл в `/usr/lib` сохраняется в
`~/.dotfiles-backup-<timestamp>/`.

Ручная установка:

```sh
sudo install -D -m 755 hosts/ambb/system-sleep/rtw88-reload \
  /usr/lib/systemd/system-sleep/rtw88-reload
```

## Проверка

После обычного suspend (закрыть крышку или `systemctl suspend`):

```sh
journalctl -b -t rtw88-sleep            # unloading/loading around suspend
nmcli -t -f DEVICE,STATE,CONNECTION dev | grep wlp1s0
sudo dmesg | grep -iE 'D3hot|mac power on failed|Hardware became unavailable'
```

В логе должны быть две записи `rtw88-sleep` (unloading перед сном, loading
после), `wlp1s0` — `connected`, а grep по ошибкам — пустой. Sleep-хук
отрабатывает только при сне через systemd; `rtcwake -m mem` пишет в
`/sys/power/state` напрямую и его обходит. Для теста с автопробуждением:

```sh
sudo rtcwake -m no -s 30
sudo systemctl suspend --ignore-inhibitors
```

## Откат

```sh
sudo rm /usr/lib/systemd/system-sleep/rtw88-reload
```

Если будущее ядро/прошивка починят resume, хук можно убрать и проверить один
цикл сна: ошибок `D3hot`/`mac power on failed` быть не должно.
