#!/bin/bash
# Сценарные тесты phone-kit на подставном adb (tests/mock_adb.py) в PowerShell 7 (pwsh).
# Запуск из корня репозитория: bash tests/run.sh   Код выхода 1 — если какой-то сценарий не прошёл.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
ADB="$ROOT/tests/mock_adb.py"
chmod +x "$ADB"
FAIL=0

# run NAME BRAND INPUT [keep] -> вывод в $WORK/NAME.log
run() {
  local name=$1 brand=$2 input=$3 keep=${4:-}
  local kit="$WORK/kit-$brand"   # один набор на марку: откат находит журнал предыдущего прогона
  mkdir -p "$kit/data"
  cp "$ROOT/phonekit.ps1" "$kit/"; cp "$ROOT"/data/*.tsv "$kit/data/"; mkdir -p "$kit/data/lang"; cp "$ROOT"/data/lang/*.json "$kit/data/lang/"
  export MOCK_BRAND=$brand MOCK_STATE="$WORK/$brand.json"
  [ -z "$keep" ] && rm -f "$MOCK_STATE"
  printf "$input" | timeout 600 pwsh -NoProfile -File "$kit/phonekit.ps1" -AdbPath "$ADB" -Lang ru -NoUpdateCheck -NoPause -Console ${KIT_ARGS:-} > "$WORK/$name.log" 2>&1
}
# expect NAME "текст" — текст должен быть в выводе; reject NAME "текст" — не должен
expect() { if grep -qF -- "$2" "$WORK/$1.log"; then echo "PASS $1: $2"; else echo "FAIL $1: нет «$2»"; FAIL=1; fi; }
reject() { if grep -qF -- "$2" "$WORK/$1.log"; then echo "FAIL $1: есть «$2»"; FAIL=1; else echo "PASS $1: нет «$2»"; fi; }
state() { if grep -qF -- "$2" "$WORK/$1.json"; then echo "PASS state $1: $2"; else echo "FAIL state $1: нет $2"; cat "$WORK/$1.json"; FAIL=1; fi; }
nostate() { if grep -qF -- "$2" "$WORK/$1.json"; then echo "FAIL state $1: есть $2"; cat "$WORK/$1.json"; FAIL=1; else echo "PASS state $1: нет $2"; fi; }

# 1. Samsung: диагностика — только чтение
run s_diag samsung '1\nТест\n'
expect s_diag 'Архив:'
expect s_diag 'подозрительное: com.hidden.spy.svc'
expect s_diag 'Отчёт для клиента:'
reject s_diag 'Exception'
# банк, поставленный файлом, и предустановленный Samsung Kids — не «подозрительные»; Samsung Kids сам по себе — не детский телефон
reject s_diag 'подозрительное: ru.sberbankmobile'
reject s_diag 'подозрительное: com.sec.android.app.kidshome'
reject s_diag 'Детское устройство'
reject s_diag 'подозрительное: ru.vk.store'
reject s_diag 'подозрительное: com.samsung.android.app.homestar'
reject s_diag 'подозрительное: com.monotype.android.font.oppobigsans'
reject s_diag 'подозрительное: com.android.samsung.utilityagent'
reject s_diag 'подозрительное: com.google.android.safetycore'
reject s_diag 'подозрительное: com.housecleaning.asmr.makeover.home'
MOCK_KIDS=1 run s_kids samsung '1\nТест\n'
expect s_kids 'Детское устройство'
nostate samsung 'rubin'

# 2. Samsung: оптимизация по умолчанию + перезагрузка с проверкой, затем откат
run s_opt samsung '2\nТест\n\nда\n\nда\n'
expect s_opt 'отключён com.samsung.android.rubin.app'
expect s_opt 'после перезагрузки всё отключённое осталось отключённым'
reject s_opt 'kgclient'
state samsung 'com.samsung.android.rubin.app'
run s_rest samsung '3\n\n\nда\n' keep
expect s_rest 'откат завершён'
nostate samsung 'rubin'

# 3. Xiaomi: прошивка не даёт отключить -> убрать для пользователя 0, DNS, затем откат
run x_opt xiaomi '2\nРедми\n4\n\nда\n\n\n'
reject x_opt 'Запретить работу в фоне: com.google.android.verifier'
reject x_opt 'Запретить работу в фоне: pro.vitalii.andropods'
reject x_opt 'подозрительное: com.mobiletrendyapps.speaker.cleaner.remove.water'
expect x_opt 'убран для пользователя com.miui.msa.global'
expect x_opt 'частный DNS -> dns.adguard-dns.com'
state xiaomi 'com.miui.msa.global'
grep -q '12. БЫЛО / СТАЛО' "$WORK"/kit-xiaomi/reports/*/report.txt && echo "PASS x_opt: было / стало" || { echo "FAIL x_opt: нет «было / стало»"; FAIL=1; }
grep -q 'Что занимает память' "$WORK"/kit-xiaomi/reports/*/report.txt && echo "PASS x_opt: раздел памяти" || { echo "FAIL x_opt: нет раздела памяти"; FAIL=1; }
grep -q 'Расход батареи по приложениям' "$WORK"/kit-xiaomi/reports/*/report.txt && echo "PASS x_opt: расход батареи" || { echo "FAIL x_opt: нет расхода батареи"; FAIL=1; }
awk '/Запущено процессов/ { if ($3+0 > 1) ok=1 } END { exit ok?0:1 }' "$WORK"/kit-xiaomi/reports/*/report.txt && echo "PASS x_opt: число процессов в «было / стало»" || { echo "FAIL x_opt: число процессов в «было / стало» = 1"; FAIL=1; }
ls "$WORK"/kit-xiaomi/reports/*/client_report.html >/dev/null 2>&1 && echo "PASS x_opt: отчёт для клиента" || { echo "FAIL x_opt: нет client_report.html"; FAIL=1; }
# 3б. Выборочный откат: только запись 1 (настройка анимации), остальное остаётся в журнале
run x_part xiaomi '3\n\n1\nда\n' keep
expect x_part 'Откатываю выбранные: 1 из'
expect x_part 'В журнале осталось записей'
state xiaomi 'com.miui.msa.global'
run x_rest xiaomi '3\n\n\nда\n' keep
expect x_rest 'возвращён com.miui.msa.global'
nostate xiaomi 'msa.global'
nostate xiaomi 'adguard'

# 4. Поломка рабочего стола после партии -> откат партии и стоп
MOCK_BREAK=com.facebook.services run x_brk xiaomi '2\nТ\n\nда\n\n\n'
expect x_brk 'откатываю партию и останавливаюсь'
nostate xiaomi 'com.facebook.services'

# 5. DNS не работает в сети -> автооткат DNS
MOCK_DNSBROKEN=1 run x_dns xiaomi '2\nТ\n4\n\nда\n\n\n'
expect x_dns 'не работает в этой сети'
nostate xiaomi 'adguard'

# 5б. План: номер у отмеченного снимает галочку -> подсказка и предупреждение перед «да»; «нет» -> ничего не менялось
run x_tog xiaomi '2\nТ\n5-12 17 18\n\nнет\n'
expect x_tog 'Галочка СНЯТА (не будет сделано): 5 6 7 8 9 10 11 12 17 18'
expect x_tog 'С 10 пунктов «реклама, сбор данных, мусор» галочка снята'
expect x_tog 'Отменено — ничего не менялось'
nostate xiaomi 'msa.global'

# 5в. Только диагностика -> напоминание, что ничего не отключено
expect s_diag 'Это была только ДИАГНОСТИКА'

# 6. Wi-Fi: окно сопряжения не найдено, порт с главного экрана -> подсказка; затем верный ввод
MOCK_WIFI=1 MOCK_NOMDNS=1 run w_fault xiaomi '1\nТ\nw\n192.168.1.113:41235\n111111\nw\n123456\n192.168.1.113 : 37123\n123456\n'
expect w_fault 'введён порт с главного экрана'
expect w_fault 'Нужно IP и порт через двоеточие'
expect w_fault 'Сопряжение прошло'
expect w_fault 'Архив:'

# 6а. Wi-Fi: в кэше mDNS мусорное окно «10.148.34.2:36» -> не берём; на экране кода можно вернуться назад (Q)
MOCK_WIFI=1 MOCK_MDNSJUNK=1 run w_back xiaomi '1\nТ\nw\nq\nq\n'
expect w_back 'нашёл окно сопряжения: 192.168.1.113:37123'
expect w_back 'Сопряжение отменено'
reject w_back '10.148.34.2:36'

# 6б. Wi-Fi + оптимизация + перезагрузка: отладка выключилась -> набор сам видит окно сопряжения и просит код
MOCK_WIFI=1 run w_reboot xiaomi '2\nТ\nw\n123456\n\nда\n\nда\n123456\n'
expect w_reboot 'вижу окно сопряжения на телефоне'
expect w_reboot 'Сопряжение прошло, подключаюсь'
expect w_reboot 'после перезагрузки всё отключённое осталось отключённым'

# 6в. Память телефона (пункт 4): мусор удаляется сразу; перенос — копия на «компьютер», проверка размера, только потом удаление;
#     файл с апострофом в имени копируется, но с телефона не удаляется; оборванная копия (BROKEN*) остаётся на телефоне; затем откат заливает обратно
SD="$WORK/sdcard"; CP="$WORK/copies"; rm -rf "$SD" "$CP"
mk() { mkdir -p "$(dirname "$SD/$1")"; head -c "$2" /dev/urandom > "$SD/$1"; }
mk 'DCIM/Camera/IMG_0001.jpg' 900000; mk 'DCIM/Camera/IMG 0002 копия.jpg' 400000; mk "DCIM/Camera/it's.jpg" 50000; mk 'DCIM/Camera/BROKEN_0003.jpg' 100000
mk 'DCIM/.thumbnails/t1.jpg' 200000; mk 'Download/app-release.apk' 300000; mk 'Download/doc.pdf' 100000; mk 'Download/film.mkv' 3200000; mk 'Documents/backup.zip' 2600000
mk 'Android/data/org.telegram.messenger/cache/c1' 500000; mk 'Android/media/com.whatsapp/WhatsApp/Media/WhatsApp Images/IMG-1.jpg' 1100000
MOCK_SDCARD="$SD" KIT_ARGS="-CopyTo $CP -BigMb 2" run st_mem samsung '4\nТест\n4 5 7\n\nда\n'
expect st_mem 'Удалено: Миниатюры галереи'
expect st_mem 'Удалено: Кэш Telegram'
expect st_mem 'Установочные файлы .apk'
expect st_mem 'film.mkv'
expect st_mem 'backup.zip'
expect st_mem 'с телефона удалены'
expect st_mem 'не скопировались'
expect st_mem 'необычными символами'
expect st_mem 'Освобождено на телефоне'
expect st_mem 'Архив:'
ls "$WORK"/kit-samsung/reports/*_storage.zip >/dev/null 2>&1 && echo "PASS st_mem: архив пункта 4" || { echo "FAIL st_mem: нет архива пункта 4"; FAIL=1; }
reject st_mem 'Exception'
fs() { if [ $1 "$2" ]; then echo "PASS st_mem: $3"; else echo "FAIL st_mem: $3"; FAIL=1; fi; }
fs '! -e' "$SD/DCIM/.thumbnails" 'миниатюры удалены'
fs '! -e' "$SD/Android/data/org.telegram.messenger/cache" 'кэш Telegram удалён'
fs '! -e' "$SD/Download/app-release.apk" 'apk удалён'
fs '-e' "$SD/Download/doc.pdf" 'загрузки не тронуты'
fs '! -e' "$SD/DCIM/Camera/IMG_0001.jpg" 'фото перенесено'
fs '! -e' "$SD/DCIM/Camera/IMG 0002 копия.jpg" 'фото с пробелом и кириллицей перенесено'
fs '-e' "$SD/DCIM/Camera/it's.jpg" 'имя с апострофом осталось на телефоне'
fs '-e' "$SD/DCIM/Camera/BROKEN_0003.jpg" 'оборванная копия -> файл остался на телефоне'
D=$(ls -d "$CP"/*/ 2>/dev/null | head -1)
fs '-e' "${D}DCIM/Camera/IMG_0001.jpg" 'копия на компьютере'
fs '-e' "${D}Android/media/com.whatsapp/WhatsApp/Media/WhatsApp Images/IMG-1.jpg" 'копия WhatsApp на компьютере'
cmp -s "${D}DCIM/Camera/IMG 0002 копия.jpg" /dev/null; [ -s "${D}DCIM/Camera/IMG 0002 копия.jpg" ] && echo "PASS st_mem: копия не пустая" || { echo "FAIL st_mem: копия пустая"; FAIL=1; }
MOCK_SDCARD="$SD" run st_rest samsung '3\n\n\nда\n' keep
expect st_rest 'Возвращено на телефон: 2 файлов'
[ -e "$SD/DCIM/Camera/IMG_0001.jpg" ] && [ -e "$SD/Android/media/com.whatsapp/WhatsApp/Media/WhatsApp Images/IMG-1.jpg" ] && echo "PASS st_rest: файлы вернулись" || { echo "FAIL st_rest: файлы не вернулись"; FAIL=1; }

# 6в2. Дубли: одинаковые фото в разных папках (md5 на телефоне), лишние копии — на компьютер, на телефоне остаётся одна
SD2="$WORK/sdcard2"; CP2="$WORK/copies2"; rm -rf "$SD2" "$CP2"
mkdir -p "$SD2/DCIM/Camera" "$SD2/Bluetooth" "$SD2/Pictures/Telegram"
head -c 300000 /dev/urandom > "$SD2/DCIM/Camera/A.jpg"; cp "$SD2/DCIM/Camera/A.jpg" "$SD2/Bluetooth/A копия.jpg"
head -c 300000 /dev/urandom > "$SD2/DCIM/Camera/C.jpg"   # тот же размер, другое содержимое — не дубль
head -c 200000 /dev/urandom > "$SD2/Pictures/Telegram/B.jpg"; cp "$SD2/Pictures/Telegram/B.jpg" "$SD2/Bluetooth/B.jpg"
touch -d '2024-01-01' "$SD2/Pictures/Telegram/B.jpg"
MOCK_SDCARD="$SD2" KIT_ARGS="-CopyTo $CP2" run st_dup samsung '4\nТест\n2\n\nда\n'
expect st_dup 'Дубли фото и видео — лишних копий: 2 (групп: 2)'
expect st_dup '«Дубли фото и видео»: скопировано и проверено 2 файлов'
reject st_dup 'Exception'
fd() { if [ $1 "$2" ]; then echo "PASS st_dup: $3"; else echo "FAIL st_dup: $3"; FAIL=1; fi; }
fd '-e' "$SD2/DCIM/Camera/A.jpg" 'оригинал в Камере остался'
fd '! -e' "$SD2/Bluetooth/A копия.jpg" 'копия A ушла с телефона'
fd '-e' "$SD2/DCIM/Camera/C.jpg" 'файл того же размера, но другой — не тронут'
fd '-e' "$SD2/Pictures/Telegram/B.jpg" 'самый старый B остался'
fd '! -e' "$SD2/Bluetooth/B.jpg" 'копия B ушла с телефона'
D2=$(ls -d "$CP2"/*/ 2>/dev/null | head -1)
fd '-e' "${D2}Bluetooth/A копия.jpg" 'копия A на компьютере'

# 6г. Реклама в прошивке (Realme): раздел в плане, безопасное отмечено само, магазин и браузер — только по желанию
run r_opt realme '2\nТест\n\nда\n\nнет\n'
expect r_opt 'Реклама и сбор данных в прошивке: работает служб'
expect r_opt '--- Реклама и сбор данных в прошивке ---'
expect r_opt 'отключён com.heytap.pictorial'
expect r_opt 'отключён com.nearme.statistics.rom'
expect r_opt 'Реклама в прошивке: отключено служб — 5'
reject r_opt 'Exception'
state realme 'com.heytap.pictorial'
nostate realme 'com.heytap.market'
nostate realme 'com.heytap.browser'
grep -q 'Службы рекламы и сбора данных производителя' "$WORK"/kit-realme/reports/*/report.txt && echo "PASS r_opt: реклама в отчёте" || { echo "FAIL r_opt: нет рекламы в отчёте"; FAIL=1; }

# 6д. Отчёт о сбое: непойманная ошибка -> понятное сообщение и архив (ошибка, где, вывод, собранное, журнал)
zcheck() {  # zcheck NAME ZIPGLOB файл-в-архиве текст
  local z; z=$(ls -t $2 2>/dev/null | head -1)
  if [ -n "$z" ] && python3 - "$z" "$3" "$4" <<'PY'
import sys, zipfile
z = zipfile.ZipFile(sys.argv[1]); names = z.namelist()
hit = [n for n in names if n == sys.argv[2] or n.startswith(sys.argv[2])]
sys.exit(0 if hit and sys.argv[3].encode() in z.read(hit[0]) else 1)
PY
  then echo "PASS $1: $3 содержит «$4»"; else echo "FAIL $1: в архиве нет $3 с «$4» ($z)"; FAIL=1; fi
}
PHONEKIT_TEST_CRASH=diag run c_diag realme '1\nТест\n'
expect c_diag 'Набор остановился из-за ошибки'
expect c_diag 'Пришлите этот файл'
expect c_diag '_ERROR_realme_RMX2063.zip'
reject c_diag 'Изменения, сделанные до ошибки'
zcheck c_diag "$WORK/kit-realme/reports/*_ERROR_*.zip" 'error.txt' 'Fmt-Bytes'
zcheck c_diag "$WORK/kit-realme/reports/*_ERROR_*.zip" 'error.txt' 'Phone: realme RMX2063'
zcheck c_diag "$WORK/kit-realme/reports/*_ERROR_*.zip" 'log.txt' 'Подключено: 60202e69'
PHONEKIT_TEST_CRASH=storage run c_st samsung '4\nТест\n' keep
expect c_st 'Набор остановился из-за ошибки'
zcheck c_st "$WORK/kit-samsung/reports/*_ERROR_*.zip" 'error.txt' 'Mode: storage'
zcheck c_st "$WORK/kit-samsung/reports/*_ERROR_*.zip" 'run/' ''

# 6е. «Большой» телефон: 400 системных пакетов из базы + 400 приложений; 1500 фото и 30 дублей
MOCK_BIG=400 run b_opt xiaomi '2\nТ\n\nда\n\nнет\n'
expect b_opt 'Реклама в прошивке: отключено служб'
expect b_opt 'Архив:'
reject b_opt 'остановился'
reject b_opt 'Exception'

# 6е'. HyperOS 1 (Redmi 12C ушёл в Fastboot): отключить не даёт ничего системного -> убираем для пользователя только рекламу и «ok» из ru.tsv;
#      отмеченное вручную (пасхалка, Xiaomi Музыка) не трогаем; службы безопасности и модули Google mainline в план не попадают
MOCK_REFUSEALL=1 run x_ref xiaomi '2\nТ\n19 21\n\nда\n\nнет\n'
expect x_ref 'убран для пользователя com.miui.msa.global'
expect x_ref 'не отключился com.android.egg'
expect x_ref 'не отключился com.miui.player'
reject x_ref 'убран для пользователя com.miui.player'
reject x_ref 'Отключить com.miui.guardprovider'
reject x_ref 'Отключить com.xiaomi.trustservice'
reject x_ref 'Отключить com.google.mainline.telemetry'
reject x_ref 'остановился'
state xiaomi 'com.miui.msa.global'
nostate xiaomi 'com.miui.player'
nostate xiaomi 'com.android.egg'
SD3="$WORK/sdcard3"; CP3="$WORK/copies3"; rm -rf "$SD3" "$CP3"
python3 - "$SD3" <<'PY'
import os, sys, shutil
sd = sys.argv[1]; os.makedirs(os.path.join(sd, 'DCIM/Camera')); os.makedirs(os.path.join(sd, 'Bluetooth'))
for i in range(1500): open(os.path.join(sd, 'DCIM/Camera/IMG_%05d.jpg' % i), 'wb').write(os.urandom(21000 + i * 7))
for i in range(30): shutil.copy(os.path.join(sd, 'DCIM/Camera/IMG_%05d.jpg' % i), os.path.join(sd, 'Bluetooth/copy_%05d.jpg' % i))
PY
MOCK_SDCARD="$SD3" KIT_ARGS="-CopyTo $CP3" run b_mem samsung '4\nТест\n2 3\n\nда\n'
expect b_mem 'лишних копий: 30 (групп: 30)'
expect b_mem '«Камера: фото и видео»: скопировано и проверено 1500 файлов'
expect b_mem '«Дубли фото и видео»: скопировано и проверено 30 файлов'
reject b_mem 'остановился'
n=$(find "$SD3" -type f | wc -l); [ "$n" -eq 0 ] && echo "PASS b_mem: на телефоне не осталось перенесённых файлов" || { echo "FAIL b_mem: на телефоне осталось $n файлов"; FAIL=1; }
n=$(find "$CP3" -type f | wc -l); [ "$n" -eq 1530 ] && echo "PASS b_mem: на компьютере 1530 файлов" || { echo "FAIL b_mem: на компьютере $n файлов"; FAIL=1; }

# 6ж. Антивирус удалил файл набора -> набор говорит об этом прямо
KM="$WORK/kit-miss"; rm -rf "$KM"; mkdir -p "$KM/data/lang"; cp "$ROOT/phonekit.ps1" "$KM/"; cp "$ROOT"/data/*.tsv "$KM/data/"; cp "$ROOT"/data/lang/*.json "$KM/data/lang/"; rm "$KM/data/ads.tsv"
printf 'q\n' | MOCK_BRAND=samsung MOCK_STATE="$WORK/miss.json" timeout 120 pwsh -NoProfile -File "$KM/phonekit.ps1" -AdbPath "$ADB" -Lang ru -NoUpdateCheck -NoPause -Console > "$WORK/k_miss.log" 2>&1
expect k_miss 'Не хватает файлов набора: data/ads.tsv'
expect k_miss 'Или скачайте набор заново: https://github.com/Meteoric-Potential-Unipessoal-Lda/phone-kit/releases/latest'

# 7. Пункт U на подставных данных Windows
if pwsh -NoProfile -File "$ROOT/tests/usbtest.ps1"; then echo "PASS usbtest"; else echo "FAIL usbtest"; FAIL=1; fi

# 8. Веб-интерфейс: сервер, ответы по HTTP, смена языка на ходу, отчёт
if python3 "$ROOT/tests/webtest.py" pwsh; then :; else FAIL=1; fi

# 9. Кнопка «Обновить»: неверная SHA-256 -> отказ; верная -> файлы заменены, перезапуск новой версией
if python3 "$ROOT/tests/updtest.py" pwsh; then :; else FAIL=1; fi

if [ $FAIL -ne 0 ]; then echo "=== ЕСТЬ ОШИБКИ, логи: $WORK"; for f in "$WORK"/*.log; do echo "----- $f"; tail -40 "$f"; done; exit 1; fi
echo "=== ВСЕ ТЕСТЫ ПРОШЛИ"
