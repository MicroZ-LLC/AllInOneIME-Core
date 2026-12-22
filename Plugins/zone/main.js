const PLACES = `
Beijing|北京|480||peking|china|中国
Shanghai|上海|480|
Shenzhen|深圳|480|
Guangzhou|广州|480||廣州
Hong Kong|香港|480||hongkong|hk
Taipei|台北|480||臺北|taiwan|台湾
Singapore|新加坡|480||sg
Kuala Lumpur|吉隆坡|480|
Manila|马尼拉|480||馬尼拉
Perth|珀斯|480|
Tokyo|东京|540||東京|japan|日本
Osaka|大阪|540|
Seoul|首尔|540||首爾|korea|韩国
Bangkok|曼谷|420|
Hanoi|河内|420||河內
Ho Chi Minh City|胡志明市|420||ho chi minh|saigon|西贡
Jakarta|雅加达|420||雅加達
Kathmandu|加德满都|345||加德滿都
Delhi|德里|330||new delhi|新德里|india|印度
Mumbai|孟买|330||孟買
Bangalore|班加罗尔|330||bengaluru|班加羅爾
Karachi|卡拉奇|300|
Dubai|迪拜|240||杜拜
Abu Dhabi|阿布扎比|240|
Tehran|德黑兰|210||德黑蘭
Riyadh|利雅得|180|
Doha|多哈|180|
Moscow|莫斯科|180|
Istanbul|伊斯坦布尔|180||伊斯坦堡|伊斯坦布爾
Nairobi|内罗毕|180||奈洛比
Johannesburg|约翰内斯堡|120||約翰尼斯堡
Lagos|拉各斯|60|
London|伦敦|0|eu|倫敦|uk|英国
Dublin|都柏林|0|eu
Lisbon|里斯本|0|eu
Paris|巴黎|60|eu
Berlin|柏林|60|eu
Frankfurt|法兰克福|60|eu|法蘭克福
Madrid|马德里|60|eu|馬德里
Rome|罗马|60|eu|羅馬
Amsterdam|阿姆斯特丹|60|eu
Brussels|布鲁塞尔|60|eu|布魯塞爾
Zurich|苏黎世|60|eu|蘇黎世
Vienna|维也纳|60|eu|維也納
Stockholm|斯德哥尔摩|60|eu
Oslo|奥斯陆|60|eu|奧斯陸
Copenhagen|哥本哈根|60|eu
Warsaw|华沙|60|eu|華沙
Prague|布拉格|60|eu
Athens|雅典|120|eu
Helsinki|赫尔辛基|120|eu|赫爾辛基
Kyiv|基辅|120|eu|基輔|kiev
New York|纽约|-300|us|紐約|nyc|ny|new york city
Washington|华盛顿|-300|us|華盛頓|washington dc|dc
Boston|波士顿|-300|us|波士頓
Toronto|多伦多|-300|us|多倫多
Montreal|蒙特利尔|-300|us|蒙特婁
Miami|迈阿密|-300|us|邁阿密
Atlanta|亚特兰大|-300|us|亞特蘭大
Chicago|芝加哥|-360|us
Houston|休斯敦|-360|us|休斯顿|休士頓
Dallas|达拉斯|-360|us|達拉斯
Austin|奥斯汀|-360|us|奧斯汀
Denver|丹佛|-420|us
Phoenix|凤凰城|-420||鳳凰城
Calgary|卡尔加里|-420|ab|卡加利
Edmonton|埃德蒙顿|-420|ab
Los Angeles|洛杉矶|-480|us|洛杉磯|la|l.a.
San Francisco|旧金山|-480|us|舊金山|三藩市|sf
Seattle|西雅图|-480|us|西雅圖
San Jose|圣何塞|-480|us|聖荷西
Las Vegas|拉斯维加斯|-480|us|拉斯維加斯
Vancouver|温哥华|-480|bc|溫哥華
Anchorage|安克雷奇|-540|us
Honolulu|檀香山|-600||火奴鲁鲁|hawaii|夏威夷
Mexico City|墨西哥城|-360|
Bogota|波哥大|-300||bogotá
Lima|利马|-300||利馬
Santiago|圣地亚哥|-240|cl|聖地牙哥
Sao Paulo|圣保罗|-180||聖保羅|são paulo
Buenos Aires|布宜诺斯艾利斯|-180|
Sydney|悉尼|600|au|雪梨
Melbourne|墨尔本|600|au|墨爾本
Canberra|堪培拉|600|au|坎培拉
Brisbane|布里斯班|600|
Adelaide|阿德莱德|570|au|阿德雷德
Auckland|奥克兰|720|nz|奧克蘭
Wellington|惠灵顿|720|nz|威靈頓
`;

const ABBREVIATIONS = {
  utc: [0], gmt: [0], wet: [0], bst: [60], cet: [60], cest: [120], eet: [120], eest: [180], msk: [180], gst: [240],
  ist: [330], ict: [420], hkt: [480], sgt: [480], awst: [480], jst: [540], kst: [540], acst: [570], acdt: [630],
  aest: [600], aedt: [660], nzst: [720], nzdt: [780], hst: [-600], akst: [-540], pst: [-480], pdt: [-420],
  mst: [-420], mdt: [-360], cdt: [-300], est: [-300], edt: [-240],
  et: [-300, "us"], mt: [-420, "us"], pt: [-480, "us"], ct: [-360, "us"],
};

const FILLERS = ["to", "in", "at", "vs", "time", "now", "->", "→", "=>", ">", "=", ",", "，", "、", "?", "？",
  "换算成", "換算成", "换成", "換成", "几点", "幾點", "时间", "時間", "现在", "現在", "到", "去", "转", "轉", "是", "的", "和"];

const DAY = 86400000;
const MINUTE = 60000;

function sunday(year, month, day) {
  const date = Date.UTC(year, month - 1, day);
  return date + (7 - new Date(date).getUTCDay()) % 7 * DAY;
}
const lastSunday = (year, month) => sunday(year, month + 1, 1) - 7 * DAY;

const HOUR = 60 * MINUTE;
function american(t, std, year) {
  const recent = year >= 2007;
  const start = recent ? sunday(year, 3, 8) : sunday(year, 4, 1);
  const end = recent ? sunday(year, 11, 1) : lastSunday(year, 10);
  return t >= start + 2 * HOUR - std * MINUTE && t < end + HOUR - std * MINUTE;
}

const RULES = {
  us: american,
  ab: (t, std, year) => t >= sunday(2026, 3, 8) + 9 * HOUR || american(t, std, year),
  bc: (t, std, year) => t >= sunday(2026, 3, 8) + 10 * HOUR || american(t, std, year),
  eu: (t, std, year) => t >= lastSunday(year, 3) + HOUR && t < lastSunday(year, 10) + HOUR,
  au: (t, std, year) => t < sunday(year, 4, 1) + 2 * HOUR - std * MINUTE || t >= sunday(year, 10, 1) + 2 * HOUR - std * MINUTE,
  nz: (t, std, year) => t < sunday(year, 4, 1) + 2 * HOUR - std * MINUTE || t >= lastSunday(year, 9) + 2 * HOUR - std * MINUTE,
  cl: (t, std, year) => t < sunday(year, 4, 2) + 3 * HOUR || t >= sunday(year, 9, 2) + 4 * HOUR,
};

function offsetAt(zone, t) {
  if (zone.local) return -new Date(t).getTimezoneOffset();
  return zone.std + (zone.rule && RULES[zone.rule](t, zone.std, new Date(t).getUTCFullYear()) ? 60 : 0);
}

function toInstant(zone, wall) {
  if (zone.local) {
    const w = new Date(wall), d = new Date(2000, 0, 1);
    d.setFullYear(w.getUTCFullYear(), w.getUTCMonth(), w.getUTCDate());
    d.setHours(w.getUTCHours(), w.getUTCMinutes(), 0, 0);
    return d.getTime();
  }
  if (zone.rule) {
    const summer = wall - (zone.std + 60) * MINUTE;
    if (offsetAt(zone, summer) === zone.std + 60) return summer;
  }
  return wall - zone.std * MINUTE;
}

const wallAt = (zone, t) => t + offsetAt(zone, t) * MINUTE;

function pad(value) {
  return (value < 10 ? "0" : "") + value;
}

function placeTable(zh) {
  const table = new Map();
  for (const line of PLACES.trim().split("\n")) {
    const fields = line.split("|");
    const [english, chinese, std, rule] = fields;
    const zone = { label: zh ? chinese : english, std: Number(std), rule };
    for (const name of [english, chinese].concat(fields.slice(4))) table.set(name.toLowerCase(), zone);
  }
  for (const name of Object.keys(ABBREVIATIONS)) {
    const [std, rule] = ABBREVIATIONS[name];
    table.set(name, { label: name.toUpperCase(), std, rule });
  }
  table.set("cst", zh ? { label: "CST（中国）", std: 480 } : { label: "CST (US Central)", std: -360, rule: "us" });
  const local = { label: zh ? "本地" : "local", local: true };
  for (const name of ["local", "here", "本地", "这里", "這裡"]) table.set(name, local);
  return table;
}

function readPlaces(text, zh) {
  const table = placeTable(zh);
  const names = Array.from(table.keys()).sort((a, b) => b.length - a.length);
  const word = c => c !== undefined && /[a-z0-9]/.test(c);
  const startsAt = (name, i) => text.startsWith(name, i)
    && !(word(name[0]) && word(text[i - 1])) && !(word(name[name.length - 1]) && word(text[i + name.length]));
  const places = [];
  let i = 0;
  while (i < text.length) {
    if (/\s/.test(text[i])) {
      i++;
      continue;
    }
    const offset = /^(?:utc|gmt)\s*([+-])(\d{1,2})(?::?(\d{2}))?(?![a-z0-9])/.exec(text.slice(i));
    if (offset && Number(offset[2]) <= 14 && Number(offset[3] || 0) < 60) {
      const std = (offset[1] === "-" ? -1 : 1) * (Number(offset[2]) * 60 + Number(offset[3] || 0));
      places.push({ label: "UTC" + offset[1] + Number(offset[2]) + (offset[3] ? ":" + offset[3] : ""), std });
      i += offset[0].length;
      continue;
    }
    const name = names.find(n => startsAt(n, i));
    if (name) {
      places.push(table.get(name));
      i += name.length;
      continue;
    }
    const filler = FILLERS.find(f => startsAt(f, i));
    if (filler) {
      i += filler.length;
      continue;
    }
    const unknown = /^[^\s,，]+/.exec(text.slice(i));
    const what = unknown ? unknown[0] : text[i];
    throw new Error(zh ? "不认识的地点：" + what : "Unknown place: " + what);
  }
  return places;
}

const DATES = [
  /(?<!\d)(\d{4})[-\/](\d{1,2})[-\/](\d{1,2})(?!\d)/,
  /(?:(\d{4})\s*年\s*)?(?<!\d)(\d{1,2})\s*月\s*(\d{1,2})\s*[日号號]/,
  /(today|今天)|(tomorrow|明天)|(yesterday|昨天)/,
];
const CHINESE_TIME = /(凌晨|清晨|早上|早晨|上午|中午|下午|傍晚|晚上)?\s*(?<![\d:+\-])(\d{1,2})\s*(?:[点點时時](?![间間])(?:\s*(半)|\s*(\d{1,2})(?!\d)\s*分?)?|[:：](\d{2})(?!\d))/;
const HALF_DAY_TIME = /(?<![\d:+\-])(\d{1,2})(?::(\d{2}))?\s*([ap])\.?m\.?(?![a-z])/;
const NAMED_TIME = /noon|midnight|中午|午夜/;

function readDate(text) {
  for (let kind = 0; kind < DATES.length; kind++) {
    const found = DATES[kind].exec(text);
    if (!found) continue;
    const rest = text.slice(0, found.index) + " " + text.slice(found.index + found[0].length);
    if (kind === 2) return { rest, shift: found[1] ? 0 : found[2] ? 1 : -1 };
    return { rest, year: found[1] && Number(found[1]), month: Number(found[2]), day: Number(found[3]) };
  }
  return { rest: text, shift: 0 };
}

function readTime(text, zh) {
  const bad = zh ? "没有这个时间" : "No such time";
  let hour, minute, found = CHINESE_TIME.exec(text);
  if (found && !(found[5] && !found[1] && HALF_DAY_TIME.test(text))) {
    const part = found[1];
    hour = Number(found[2]);
    minute = found[3] ? 30 : Number(found[4] || found[5] || 0);
    if (part === "下午" || part === "傍晚" || part === "晚上") {
      if (hour < 12) hour += 12;
      else if (hour === 12 && part === "晚上") hour = 0;
    } else if (part === "中午") {
      if (hour < 3) hour += 12;
    } else if (part && hour === 12) {
      hour = 0;
    }
  } else if ((found = HALF_DAY_TIME.exec(text))) {
    hour = Number(found[1]);
    minute = Number(found[2] || 0);
    if (hour < 1 || hour > 12) throw new Error(bad);
    hour = hour % 12 + (found[3] === "p" ? 12 : 0);
  } else if ((found = NAMED_TIME.exec(text))) {
    hour = found[0] === "noon" || found[0] === "中午" ? 12 : 0;
    minute = 0;
  } else {
    return { rest: text };
  }
  if (hour > 23 || minute > 59) throw new Error(bad);
  return { rest: text.slice(0, found.index) + " " + text.slice(found.index + found[0].length), hour, minute };
}

function run(input, context) {
  const zh = !!context && context.language === "zh";
  const usage = zh ? "用法：@zone 下午3点 北京 洛杉矶" : "Usage: @zone 3pm beijing la";
  const date = readDate(input.trim().toLowerCase());
  const time = readTime(date.rest, zh);
  const places = readPlaces(time.rest, zh);
  if (places.length < 1 || places.length > 2) throw new Error(usage);
  const [from, to] = places.length === 2 ? places : [{ label: zh ? "本地" : "local", local: true }, places[0]];

  const now = Date.now();
  let wall = wallAt(from, now);
  let midnight = Math.floor(wall / DAY) * DAY;
  const clock = wall - midnight;
  if (date.month !== undefined) {
    const year = date.year || new Date(wall).getUTCFullYear();
    const chosen = new Date(0);
    chosen.setUTCFullYear(year, date.month - 1, date.day);
    if (chosen.getUTCMonth() !== date.month - 1 || chosen.getUTCDate() !== date.day) {
      throw new Error(zh ? "没有这个日期" : "No such date");
    }
    midnight = chosen.getTime();
  } else {
    midnight += date.shift * DAY;
  }
  const dated = date.month !== undefined || date.shift !== 0;
  let instant = now;
  if (time.hour !== undefined) instant = toInstant(from, midnight + (time.hour * 60 + time.minute) * MINUTE);
  else if (dated) instant = toInstant(from, midnight + Math.floor(clock / MINUTE) * MINUTE);
  wall = time.hour !== undefined ? midnight + (time.hour * 60 + time.minute) * MINUTE : wallAt(from, instant);

  const there = wallAt(to, instant);
  const clockText = w => pad(new Date(w).getUTCHours()) + ":" + pad(new Date(w).getUTCMinutes());
  const days = Math.floor(there / DAY) - Math.floor(wall / DAY);
  let note = "";
  if (days) {
    const signed = (days > 0 ? "+" : "") + days;
    note = zh ? " (" + signed + "天)" : " (" + signed + (Math.abs(days) === 1 ? " day)" : " days)");
  }
  return clockText(wall) + " " + from.label + " = " + clockText(there) + " " + to.label + note;
}
