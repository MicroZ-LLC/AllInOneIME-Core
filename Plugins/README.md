# Plugins

Plugins kept with the app's source. They are **not installed with the app**: the plugin library
(Settings → Commands → Plugins → Browse Library…) publishes them, signed, from its own repository.
They're under the MIT license there and here, like the rest of [AllInOneIME-plugins](https://github.com/MicroZ-LLC/AllInOneIME-plugins).

| Plugin | Type | What it does |
| --- | --- | --- |
| `@x` | link | Opens X's composer with the text: `https://x.com/intent/post?text=…` |
| `@threads` | link | Opens Threads' composer: `https://www.threads.net/intent/post?text=…` |
| `@bsky` | link | Opens Bluesky's composer: `https://bsky.app/intent/compose?text=…` |
| `@weibo` | link | Opens Weibo's share page: `https://service.weibo.com/share/share.php?title=…` |
| `@xe` | script | Converts currencies: `@xe 100 USD CNY` → `100 USD = 670.69 CNY (1 USD = 6.7069 CNY · 2026-10-11)` |
| `@case` | script | Changes case: `@case hello world` → `Hello World`; upper, camel, snake and more |
| `@json` | script | Indents JSON, or makes it one line with `min` |
| `@base64` | script | Encodes text as Base64; `decode` turns it back |
| `@uuid` | script | Random (version 4) or time-ordered (version 7) UUIDs |
| `@password` | script | A strong random password |
| `@timestamp` | script | Unix time to date and time, and back |
| `@zone` | script | The time in another city, with summer time |
| `@lorem` | script | Placeholder paragraphs, sentences or words, Latin or Chinese |
| `@github` | script | GitHub issues as you type (`#12` → `#1234 Fix login`, Tab inserts; only numbers are looked up), and `@github <words>` searches their titles in your repositories |

A `link` plugin runs no code: the text after the command is put into the address and the page opens in
your default browser, where you post it yourself (signed in as usual). Nothing is inserted or sent by the
input method. See [docs/plugins.md](https://github.com/MicroZ-LLC/AllInOneIME/blob/mainline/docs/plugins.md) in the app's repository.

## @xe

Currency conversion, one line with the date of the rate. Rates by
[ExchangeRate-API](https://www.exchangerate-api.com) (`open.er-api.com`, no key, updated daily); when it can't be
reached, the European Central Bank's rates through [Frankfurter](https://frankfurter.dev) (`api.frankfurter.dev`,
about 30 currencies). One request a run (two when the first fails).

| You type | You get |
| --- | --- |
| `@xe 100 USD CNY` | `100 USD = 670.69 CNY (1 USD = 6.7069 CNY · 2026-10-11)` |
| `@xe USD JPY` | no amount is 1: `1 USD = 158.29 JPY (1 JPY = 0.006318 USD · 2026-10-11)` |
| `@xe 1000 日元 人民币` | `1,000 JPY = 42.35 CNY (1 JPY = 0.04235 CNY · 2026-10-11)` |
| `@xe 100 USD` | one currency: to CNY (from CNY: to USD) |
| `@xe 100 USD CNY JPY EUR` | `100 USD = 670.69 CNY · 15,829 JPY · 89.24 EUR (2026-10-11)` |

- The first currency is the one converted from; the amount can be anywhere (`usd cny 100`), stuck to a code
  (`100usd`), with separators (`1,200.5`) or `万` / `亿` / `k` (`1.5万 港币`).
- Codes in any case; `to`, `in`, `→`, `=`, `换成`, `兑`, `等于多少` and the like between them are skipped
  (`100 USD to CNY`, `100美元换成多少人民币`).
- Names and symbols: 美元 / 美金 / `$` / `US$` USD, 人民币 / 元 / 块 / `RMB` CNY, 日元 / 日币 / 円 JPY, 欧元 / `€` EUR,
  英镑 / `£` GBP, 港币 / 港元 / `HK$` HKD, 台币 / 新台币 / `NT$` TWD, 韩元 / `₩` KRW, 澳元 AUD, 加元 CAD, 新加坡元 SGD,
  瑞士法郎 CHF, 泰铢 THB, 卢比 INR, 卢布 RUB, 澳门元 MOP, 新西兰元 NZD and a few more (see `NAMES` in `main.js`).
- `¥` is the yuan (CNY), unless the other currency is the yuan: `@xe ¥1000 人民币` converts yen. Write `円`, `JPY` or
  日元 to be sure.
- Errors: `Unknown currency: XYZ`, `Couldn't get exchange rates`.
- Inside a sentence (`@reply 报价 @xe 1200 USD CNY 可以吗`) the argument is a word plus the following words without
  lowercase letters, so amounts with uppercase codes work as they are; lowercase codes, `to` / `in` or Chinese names
  end it early: quote them, `@xe「1000 日元 人民币」`.
- What's typed after `@xe` starts in Latin (like every script plugin); Chinese names work when typed in Chinese or
  inside 「…」.

## The offline tools

`case`, `json`, `base64`, `uuid`, `password`, `timestamp`, `zone` and `lorem` list no `hosts`: nothing leaves the
computer. They need AllInOneIME 0.7.9. Results with several lines keep their line breaks, except in a terminal, where
a command's result is put on one line. What's typed reaches a script with full-width punctuation turned into
half-width (`，` → `,`, `“` → `"`), as for every plugin that starts in Latin. A plugin's name is lowercase letters and
digits, a letter first, at most 24.

## @case

`@case hello world` → `Hello World`. A first word chooses another form: `upper` 大写, `lower` 小写, `title` 标题,
`sentence` 句首, `camel` 驼峰, `pascal` 帕斯卡, `snake` 蛇形, `kebab` 短横线, `constant` 常量:
`@case snake helloWorld fooBar` → `hello_world_foo_bar`. Words are split at spaces, `_`, `-` and changes of case;
acronyms stay whole (`HTTPServer` → `http_server`). `upper` and `lower` change letters only.

## @json

`@json {"a":1}` indents by 2; `@json min …` (压缩) makes one line. The text is re-spaced, never parsed into numbers:
key order, big numbers and spellings such as `1.0` or `1e5` stay as typed. Invalid JSON gives the line, the column and
what was expected. At most 200 levels of nesting.

## @base64

`@base64 hello` → `aGVsbG8=` (of the text's UTF-8). `@base64 decode aGVsbG8=` (`d`, 解码) → `hello`; the URL-safe
alphabet, missing padding and line breaks are accepted.

## @uuid

`@uuid` gives one version 4 UUID; a number from 1 to 20 gives that many, one a line; `v7` gives version 7; `upper`
(大写) gives capitals.

## @password

`@password` gives 20 characters with upper and lower case letters, digits and symbols, each at least once. A number
from 8 to 64 sets the length; `simple` (简单) keeps to letters and digits, without `0 O 1 l I`.

## @timestamp

`@timestamp` is now, in seconds (`ms`, 毫秒: milliseconds). Digits give the local date and time with the UTC offset
(up to 11 digits are seconds, 12 to 14 milliseconds, 15 and 16 microseconds). A date (`2026-12-22 15:00`, or ISO with
`Z` or an offset) gives seconds.

## @zone

`@zone 3pm beijing la` → `15:00 Beijing = 23:00 Los Angeles (-1 day)`; with one place, from the local time to it;
without a time, now. A date (`2026-07-01`, `7月1日`, `tomorrow`) may be added. About 90 cities in Chinese and English,
the usual abbreviations and `UTC+8`. `CST` is China's in Chinese and US Central in English, and the result says so.
Summer time follows the US, EU, Australian, New Zealand and Chilean rules for the date asked; Vancouver, Calgary and
Edmonton stop changing their clocks from March 2026. The rules are today's: dates before 2008 (Chile: 2023) may be an
hour off.

## @lorem

`@lorem` gives one paragraph starting `Lorem ipsum dolor sit amet`; `@lorem 3` three; `@lorem 3 sentences` (`5句`),
`@lorem 20 words` (`30词`, `字`) as asked. `zh` (中文) gives Chinese filler; its `词` counts characters.

## Random bytes (`random`)

A script plugin with `"random": true` in its `plugin.json` gets `context.random`: 512 integers from 0 to 255 from the
system's secure generator, made new in the plugin's own process for each run. They are never passed on a command line,
logged, cached or saved. Other plugins have no `context.random`. A script must throw when it runs out, never fall back
to `Math.random`.

## Installing one by hand

Copy its folder into the plugins folder; the command list has it the next time you click into a text field,
and Settings → Commands → Plugins lists it (Refresh):

```sh
mkdir -p ~/.config/allinoneime/plugins
cp -R Plugins/x ~/.config/allinoneime/plugins/
```

The folder name must match the plugin's `name`. A plugin copied by hand shows as **local (not reviewed)**.
To remove it, use Remove in Settings → Commands → Plugins or delete the folder.

## @github

GitHub issues and pull requests as suggestions (completions, 0.6.7): after `#`, the 100 most recently updated of each
repository in its `repos` preference (owner/repo, comma-separated; `MicroZ-LLC/AllInOneIME` by default), refreshed every
15 minutes while it's used, and an issue looked up by its number from 2 digits on. ⏎ or Tab inserts the chosen row, the
number and its title, `#1234 Fix login`; in chat apps the address too, `#1234 Fix login https://github.com/…/issues/1234`;
in terminals and code editors `#1234`. Only what wasn't typed goes in. Settings → General → Insert (or an
app's own, under "In these apps" there) can choose with title, or with title and link, instead. A token (optional, its `token`
preference, kept in the keychain) reads private repositories. Only `api.github.com` is reached, and only once its
completions are turned on in Settings → Commands → Plugins (the lookup sends what follows `#`). `@github <words>` lists the
matching issues and PRs with their addresses.
