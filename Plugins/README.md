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
| `@json` | script | Indents JSON, or makes it one line with `min` |
| `@base64` | script | Encodes text as Base64; `decode` turns it back |
| `@uuid` | script | Random (version 4) or time-ordered (version 7) UUIDs |
| `@timestamp` | script | Unix time to date and time, and back |
| `@zone` | script | The time in another city, with summer time |
| `@github` | script | GitHub issues as you type (`#12` → `#1234 Fix login`, Tab inserts; only numbers are looked up), and `@github <words>` searches their titles in your repositories |

A `link` plugin runs no code: the text after the command is put into the address and the page opens in
your default browser, where you post it yourself (signed in as usual). Nothing is inserted or sent by the
input method. See [docs/plugins.md](https://github.com/MicroZ-LLC/AllInOneIME/blob/mainline/docs/plugins.md) in the app's repository.

## Category and samples

`plugin.json`, and a plugin's entry in the library's `index.json`, may also have:

```json
"category": "calculate",
"sample": {
  "en": [["100 USD CNY", "100 USD = 670.69 CNY"]],
  "zh": [["100 美元 人民币", "100 USD = 670.69 CNY"]]
}
```

- `category`: `calculate`, `lookup`, `text`, `developer` or `post`. Anything else is the same as none.
- `sample`: what the library's page plays before the plugin is installed, 1 to 3 `[typed, result]` pairs for each
  language; a `link` plugin's are `[typed]`. The typed text is without `@name`. A malformed pair, or one with a part
  over 100 characters, is dropped, as are pairs after the third; neither field ever keeps a plugin or the index from
  loading. Chinese falls back to `en`. With no sample the page shows the summary.
- Older apps ignore both.

The library shows a plugin by the start of its summary, up to the first `：` or `:` (else the first `，`, `(` or `（`);
a summary with none of these shows the plugin's name.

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

## Input as it is (`exact`)

What is typed after a script plugin's command has its full-width punctuation made half-width (`，` becomes `,`). With
`"exact": true` in its `plugin.json` the script gets the text as it is; typing still starts in Latin.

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
