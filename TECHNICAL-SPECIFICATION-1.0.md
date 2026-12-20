# Техническая спецификация

# Эталонная инфраструктура Surik и целевая интеграция Jitsi

**Редакция:** 1.0\
**Дата снимка:** 19.12.2026\
**Статус:** фактическое обследование офисной системы; Jitsi-интеграция
ещё не реализована\
**Целевая ОС:** Debian GNU/Linux 12 (Bookworm), amd64

## 1. Назначение и достоверность

Документ фиксирует фактические версии, происхождение пакетов, службы,
пути конфигураций и обезличенные примеры. Это не жёсткий список версий
для всех будущих серверов.

Для происхождения пакета применяются статусы: - **Подтверждён** ---
точный APT origin виден в сохранённом `apt-cache policy`. - **Источник
известен не полностью** --- пакет/версия определены, но URI или ключ
репозитория не зафиксированы. - **Не установлен** --- данных
недостаточно; источник нельзя угадывать.

## 2. Эталонная платформа

  Параметр                                  Значение
  ----------------------------------------- --------------------------------
  ОС                                        Debian GNU/Linux 12 (Bookworm)
  Архитектура                               amd64
  Пакетная система                          APT/dpkg
  Менеджер служб                            systemd
  Привязка к модели CPU/RAM/диску           Нет
  Привязка к IP/провайдеру/топологии сети   Нет

## 3. Пакеты и происхождение

  -------------------------------------------------------------------------------------------------
  Компонент / пакет           Наблюдавшаяся версия           Источник             Примечание
  --------------------------- ------------------------------ -------------------- -----------------
  `prosody`                   `13.0.8-1~bookworm1`           Внешний              Установлен,
                                                             APT-репозиторий      служба работает
                                                             Prosody; точный      
                                                             URI/key не сохранён  

  MariaDB Server              `10.11.19-MariaDB-0+deb12u1`   APT; точная строка   Установлен,
                                                             `apt-cache policy`   служба работает
                                                             не сохранена         

  `nginx-extras`              `1.22.1-9+deb12u12`            Debian Bookworm      Установлен,
                                                             security,            служба работает
                                                             подтверждено         

  `coturn`                    `4.6.1-1`                      Debian package;      Установлен,
                                                             точный policy output служба работает
                                                             не сохранён          

  Certbot                     `2.1.0`                        APT; точный origin   Timer включён
                                                             не сохранён          

  `openjdk-17-jre-headless`   `17.0.21.1+2-1~deb12u1`        Debian Bookworm      Установлен
                                                             security,            
                                                             подтверждено         

  `lua5.4`                    `5.4.4-3+deb12u1`              Debian Bookworm main Установлен

  `lua-dbi-mysql`             `0.7.2-4`                      Debian Bookworm main Установлен

  `lua-sql-mysql`             `2.6.0-2`                      Debian Bookworm main Установлен

  `openssl`                   `3.0.22-1~deb12u2`             Debian Bookworm      Установлен
                                                             security             
  -------------------------------------------------------------------------------------------------

Для MariaDB, Prosody, coturn и Certbot в следующем снимке требуется
сохранить `apt-cache policy`, APT URI/suite/component и fingerprint
ключа. Не выдавать предположение за подтверждённый источник.

### 3.1. Остатки старой установки Jitsi

  --------------------------------------------------------------------------
  Пакет                     Состояние dpkg          Версия
  ------------------------- ----------------------- ------------------------
  `jibri`                   установлен (`ii`)       `8.0-245-gc238ad7-1`

  `jitsi-meet-web`          установлен (`ii`)       `1.0.9644-1`

  `jicofo`                  конфиги остались (`rc`) `1.0-1233-1`

  `jitsi-meet`              конфиги остались (`rc`) `2.0.10431-1`

  `jitsi-meet-prosody`      конфиги остались (`rc`) `1.0.9644-1`

  `jitsi-meet-turnserver`   конфиги остались (`rc`) `1.0.9644-1`

  `jitsi-meet-web-config`   конфиги остались (`rc`) `1.0.9644-1`

  `jitsi-videobridge2`      конфиги остались (`rc`) `2.3-358-gf8efaa72c-1`
  --------------------------------------------------------------------------

Источник старых Jitsi-пакетов не подтверждён сохранённым выводом. Это не
рабочая Jitsi-система: Jicofo отсутствует как рабочая служба, JVB был
failed. Не удалять остатки до проверки зависимостей и резервирования.

## 4. Prosody

### 4.1. Служба и пути

  Параметр              Значение
  --------------------- --------------------------------
  Версия                Prosody 13.0.8
  Пакет                 `prosody`
  Конфиг                `/etc/prosody/prosody.cfg.lua`
  Модули Debian         `/usr/lib/prosody/modules`
  Данные                `/var/lib/prosody`
  Сертификаты           `/etc/prosody/certs`
  Пользователь/группа   `prosody:prosody`
  Служба                `prosody.service`
  Состояние             active/running, enabled

Конфигурация монолитная; `/etc/prosody/conf.avail` и
`/etc/prosody/conf.d` отсутствовали. Интеграция Jitsi должна учитывать
это и не допускать безусловной перезаписи основного конфига пакетными
скриптами.

### 4.2. Аутентификация и общие параметры

Наблюдавшиеся настройки (пример обезличен):

``` lua
data_path = "/var/lib/prosody"
plugin_paths = { "/var/lib/prosody/custom_plugins" }
certificates = "/etc/prosody/certs"

allow_registration = false
authentication = "internal_hashed"
password_hash = "SHA-256"
c2s_require_encryption = true

modules_disabled = { "s2s" }
```

Включены `saslauth`, `sasl2`, `sasl_ssdp`; для корпоративного
VirtualHost отключены `PLAIN`, `OAUTHBEARER` и `DIGEST-MD5`. SASL2 и
XEP-0474 --- защищаемая часть действующей конфигурации.

`password_hash = "SHA-256"` --- параметр хранения паролей, не название
SASL SCRAM-механизма. Не ослаблять SASL-политику ради Jitsi без
отдельного решения и регрессионной проверки Monal/Conversations.

### 4.3. SQL

``` lua
storage = "sql"

sql = {
    driver = "MySQL";
    database = "xmpp_database";
    username = "xmpp_service_user";
    password = "<SECRET>";
    host = "localhost";
}

sql_manage_tables = true
```

Фактически: MariaDB 10.11.19; база использует `utf8mb4`; таблицы Prosody
и архивов --- InnoDB; MariaDB слушает только `127.0.0.1`.

**Отклонение:** у SQL-пользователя Prosody обнаружены широкие права на
схему, включая DDL. ТЗ требует минимально необходимых прав. Сначала
определить требования `sql_manage_tables`; не отзывать права вслепую.

### 4.4. Включённые модули

``` lua
modules_enabled = {
    "roster"; "saslauth"; "sasl2"; "sasl_ssdp";
    "tls"; "disco"; "ping";
    "vcard_legacy"; "pep"; "private"; "blocklist"; "bookmarks";
    "mam"; "carbons"; "offline"; "smacks";
    "csi"; "csi_simple"; "cloud_notify";
    "websocket"; "bosh";
    "turn_external"; "admin_shell";
}
```

`vcard4` закомментирован. S2S отключён. Системные `mod_cloud_notify`,
`mod_mam`, `mod_muc_mam`, `mod_http_file_share` и `mod_turn_external`
принадлежат пакету Prosody.

### 4.5. Дополнительные LuaRocks

  -----------------------------------------------------------------------
  Модуль                  Версия                  Источник
  ----------------------- ----------------------- -----------------------
  `mod_sasl2`             `37-1`                  Prosody Community
                                                  Modules archive commit
                                                  `aaf92bf929e5`

  `mod_sasl_ssdp`         `9-1`                   Prosody Community
                                                  Modules archive commit
                                                  `86989059de5b`
  -----------------------------------------------------------------------

Установлены в `/var/lib/prosody/custom_plugins/share/lua/5.4/`. При
воспроизводимой установке фиксировать исходный archive/commit и
checksum; не заменять произвольной latest-версией.

### 4.6. MAM и MUC

Личная история:

``` lua
default_archive_policy = true
archive_expires_after = "1y"
max_archive_query_results = 50
```

Групповой MUC использует закрытые комнаты по умолчанию, постоянные
комнаты, MUC MAM и срок хранения `1y`. Пример:

``` lua
Component "conference.example.invalid" "muc"
    restrict_room_creation = "local"
    muc_room_default_public = false
    muc_room_default_public_jids = false
    muc_room_default_members_only = true
    muc_room_default_persistent = true
    muc_room_allow_persistent = true
    muc_room_allow_public = false
    muc_room_default_history_length = 0
    muc_log_by_default = true
    log_all_rooms = true
    muc_log_presences = false
    muc_log_expires_after = "1y"
    muc_mam_allow_unjoined_queries = false
```

### 4.7. HTTP и файловое хранилище

Prosody HTTP слушает только loopback:

``` lua
http_ports = {5280}
http_interfaces = {"127.0.0.1"}
https_ports = {}
trusted_proxies = {"127.0.0.1"}
consider_bosh_secure = true
consider_websocket_secure = true
```

File Share (XEP-0363), пример:

``` lua
Component "upload.example.invalid" "http_file_share"
    http_external_url = "https://upload.example.invalid/"
    http_file_share_size_limit = 100 * 1024 * 1024
    http_file_share_daily_quota = 1024 * 1024 * 1024
    http_file_share_global_quota = 50 * 1024 * 1024 * 1024
    http_file_share_expires_after = "1y"
    modules_disabled = { "s2s" }
```

Для восстановления нужны и дамп MariaDB, и физические файлы из каталога
данных Prosody.

### 4.8. TURN discovery

``` lua
turn_external_host = "turn.example.invalid"
turn_external_port = 3478
turn_external_tcp = true
turn_external_tls_port = 5349
turn_external_secret = "<SECRET>"
turn_external_ttl = 86400
```

Секрет не публикуется. Изменения `mod_turn_external` согласовывать с
проверкой Monal/Conversations.

## 5. MariaDB

  Параметр                           Наблюдавшееся значение
  ---------------------------------- --------------------------------------------
  Версия                             `10.11.19-MariaDB-0+deb12u1`
  Служба                             `mariadb.service`, active/running, enabled
  bind-address                       `127.0.0.1`
  Character set                      `utf8mb4`
  Collation сервера                  `utf8mb4_general_ci`
  Engine                             InnoDB
  `innodb_file_per_table`            ON
  `innodb_flush_log_at_trx_commit`   1

На сервере могут находяться базы других сервисов. Инсталлятор не должен
менять глобальные настройки, чужие схемы, пользователей и grants без
отдельного согласованного плана.

## 6. Nginx

  Параметр         Значение
  ---------------- ----------------------------------------------------------
  Пакет/версия     `nginx-extras 1.22.1-9+deb12u12`
  Источник         Debian Bookworm security
  Служба           `nginx.service`, active/running, enabled
  Worker user      `www-data`
  Главный конфиг   `/etc/nginx/nginx.conf`
  Сайты            `/etc/nginx/sites-available`, `/etc/nginx/sites-enabled`

Nginx обслуживает HTTPS и проксирует `/xmpp-websocket` и `/http-bind` на
`127.0.0.1:5280`. Существуют отдельные сайты файлового обмена и других сервисов.
Их и глобальный `nginx.conf` сохранять. Jitsi должен получить отдельный
site-файл; перед reload выполнять `nginx -t`.

## 7. coturn

  Параметр              Значение
  --------------------- -------------------------------------------
  Пакет/версия          `coturn 4.6.1-1`
  Служба                `coturn.service`, active/running, enabled
  Пользователь/группа   `turnserver:turnserver`
  Конфиг                `/etc/turnserver.conf`
  Права                 `0640 root:turnserver`

Обезличенные параметры:

``` ini
listening-port=3478
tls-listening-port=5349
min-port=49152
max-port=49252
realm=example.invalid
server-name=example.invalid
fingerprint
use-auth-secret
static-auth-secret=<SECRET>
cert=/etc/coturn/certs/example.invalid.crt
pkey=/etc/coturn/certs/example.invalid.key
no-tlsv1
no-tlsv1_1
no-dtls
no-tcp-relay
no-cli
no-multicast-peers
user-quota=12
total-quota=80
```

В исходном конфиге есть `listening-ip`, `relay-ip`, `external-ip` и
`denied-peer-ip`; адреса не публикуются. Правила запрещают relay к
частным диапазонам RFC1918. В логах наблюдались отклонённые попытки к
частным адресам. Не ослаблять запреты глобально; возможные исключения
--- только узкие и обоснованные.

## 8. systemd overrides

Prosody: `/etc/systemd/system/prosody.service.d/override.conf`

``` ini
[Unit]
Requires=mariadb.service

[Service]
Restart=on-failure
RestartSec=5s
```

coturn: `/etc/systemd/system/coturn.service.d/override.conf`

``` ini
[Unit]
Wants=network-online.target
After=network-online.target

[Service]
RestartSec=5s
```

Эти drop-ins являются частью эталонной конфигурации; не удалять и не
перезаписывать.

## 9. TLS / Certbot

Certbot `2.1.0`, включён `certbot.timer`. Deploy hook обрабатывает
выбранную lineage, копирует сертификаты в каталоги Prosody и coturn с
нужными владельцами/правами и применяет обновления к службам.

В Git допускается только обезличенный пример hook. Не публиковать
реальные lineage-пути, PEM, приватные ключи или секреты. Для Jitsi
определить отдельную схему сертификата/доступа; не переписывать
существующие renewal-конфиги и hooks автоматически.

## 10. Сетевые endpoints из снимка

  Порт           Протокол       Назначение
  -------------- -------------- ------------------------------------------------------
  80, 443        TCP            Nginx
  5222           TCP            Prosody XMPP
  5280           TCP loopback   Prosody HTTP
  3306           TCP loopback   MariaDB
  3478           TCP/UDP        coturn
  5349           TCP            coturn TLS
  49152--49252   UDP relay      coturn
  10000          TCP            В снимке занят посторонним `miniserv.pl`; это не JVB

UDP 10000 в снимке не слушался. JVB не работал. Перед установкой JVB
заново обнаружить владельцев TCP/UDP портов; не считать порт свободным
только по старому снимку.

## 11. Резервное копирование

Доступны `mariadb-dump`, `rsync`, `tar`, `zstd`, `sha256sum`, `flock`.
Обнаруженного прикладного backup timer для XMPP/Jitsi нет;
`dpkg-db-backup.timer` не является резервированием корпоративной
системы.

Резервная копия должна включать: 1. дамп MariaDB с таблицами
Prosody/MAM/MUC MAM; 2. `/etc/prosody`; 3. `/var/lib/prosody`, включая
custom plugins и бинарные файлы; 4. относящиеся к системе Nginx
site-файлы; 5. coturn config и systemd drop-ins; 6. systemd drop-ins
Prosody/coturn; 7. манифест версий и источников пакетов.

Локальный защищённый backup может содержать секретные конфиги; Git и
диагностические архивы --- нет. Процедура backup/restore пока не
считается принятой, пока восстановление не проверено на отдельной
площадке.

## 12. Отклонения и открытые вопросы

  -----------------------------------------------------------------------
  Наблюдение                          Действие
  ----------------------------------- -----------------------------------
  Prosody использует монолитный       Проектировать интеграцию под
  конфиг без `conf.d`                 фактическую структуру; не допускать
                                      перезаписи

  SASL2/XEP-0474 установлены custom   Сохранить версии, commits и
  LuaRocks                            checksums

  SQL grants шире минимально          Проверить требования
  необходимых                         `sql_manage_tables`; затем принять
                                      решение

  Остались пакеты старого Jitsi       Не считать Jitsi работающим;
                                      очистка только после аудита и
                                      backup

  Jicofo отсутствует, JVB failed      Jitsi-интеграция не реализована

  TCP 10000 занят посторонним         Проверить TCP и UDP конфликты перед
  процессом                           JVB

  coturn блокирует relay к private    Не ослаблять без конкретного теста
  ranges                              

  Для части пакетов не сохранён APT   Получить `apt-cache policy` и
  origin                              метаданные источников

  Backup/restore не проверен          Не выполнять рискованные изменения
                                      до проверенной копии

  Jitsi auth не проверена с           Выбрать и испытать механизм до
  корпоративным Prosody               заявления о едином пароле
  -----------------------------------------------------------------------

## 13. Фиксация происхождения и совместимости

Для каждого значимого пакета фиксировать: - имя и установленную
версию; - candidate version; - APT URI, suite и component; - fingerprint
ключа; - способ установки; - дату проверки; - важные maintainer-script
side effects.

Версии классифицировать как **наблюдавшиеся**, **практически
проверенные**, **поддерживаемый диапазон** (только при наличии
доказательств) и **неизвестные**. Версия Nginx или другого пакета,
отличающаяся от эталона, не является автоматическим отказом: нужно
оценить совместимость и показать оператору результат.

## 14. Правила обезличивания примеров

Использовать: - домены `example.invalid`, `xmpp.example.invalid`,
`upload.example.invalid`, `meet.example.invalid`; - документационные
IP-диапазоны RFC 5737 или loopback; - `<SECRET>` для секретов; -
нейтральные имена БД и пользователей.

Не публиковать реальные домены, IP, пароли, хеши, TURN-секреты,
сертификаты, ключи и дампы.

## 15. Целевая Jitsi-интеграция (ещё не установлена)

  Компонент             Назначение                      Статус
  --------------------- ------------------------------- ------------------
  Jitsi Meet Web        Браузерный интерфейс            Не начато
  Jicofo                Conference focus                Не начато
  Jitsi Videobridge     Медиамост                       Не начато
  Prosody integration   XMPP-компоненты Jitsi           Не проверено
  Nginx site            HTTPS/reverse proxy Jitsi       Не начато
  coturn reuse          TURN для подходящих сценариев   Требует проверки

До установки определить точные версии и APT origin, выполнить APT
simulation, изучить maintainer scripts и их влияние на
Prosody/Nginx/coturn. Не допускать автоматической замены корпоративного
Prosody config, Nginx global config, существующих сайтов, TURN-секрета
или Certbot renewal state.

## 16. Актуализация

Снимок отражает обследование 19.12.2026 и переданные оператором
сведения. Перед каждым значимым этапом повторно проверять
версии/источники затрагиваемых пакетов, службы, слушающие сокеты и
файлы, которые планируется изменить. После фактического применения и
проверки обновлять эту спецификацию.
