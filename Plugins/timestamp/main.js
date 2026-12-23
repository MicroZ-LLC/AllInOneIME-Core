function pad(value, width) {
  let text = String(value);
  while (text.length < width) text = "0" + text;
  return text;
}

function fromDigits(text, zh) {
  const negative = text[0] === "-";
  const digits = negative ? text.slice(1) : text;
  const outOfRange = zh ? "时间戳超出范围" : "Timestamp out of range";
  if (digits.length > 16) throw new Error(outOfRange);
  const places = digits.length <= 11 ? 0 : digits.length <= 14 ? 3 : 6;
  let seconds = Number(places ? digits.slice(0, -places) : digits);
  let fraction = places ? Number(digits.slice(-places)) : 0;
  if (negative) {
    seconds = -seconds;
    if (fraction) {
      seconds -= 1;
      fraction = Math.pow(10, places) - fraction;
    }
  }
  const date = new Date(seconds * 1000);
  const year = date.getFullYear();
  if (!(year >= 0 && year <= 9999)) throw new Error(outOfRange);
  const offset = -date.getTimezoneOffset();
  const size = Math.abs(offset);
  return pad(year, 4) + "-" + pad(date.getMonth() + 1, 2) + "-" + pad(date.getDate(), 2) + " "
    + pad(date.getHours(), 2) + ":" + pad(date.getMinutes(), 2) + ":" + pad(date.getSeconds(), 2)
    + (fraction ? "." + pad(fraction, places) : "")
    + " " + (offset < 0 ? "-" : "+") + pad(Math.floor(size / 60), 2) + ":" + pad(size % 60, 2);
}

const DATE = /^(\d{4})([-\/])(\d{1,2})\2(\d{1,2})(?:(?:\s+|t)(\d{1,2}):(\d{2})(?::(\d{2})(?:\.(\d+))?)?\s*(z|[+-]\d{2}(?::?\d{2})?)?)?$/i;

function toMilliseconds(text, zh) {
  const parts = DATE.exec(text);
  if (!parts) {
    throw new Error(zh ? "用法：@timestamp [毫秒] 1797951600 或 2026-12-22 15:00" : "Usage: @timestamp [ms] 1797951600 or 2026-12-22 15:00");
  }
  const year = Number(parts[1]), month = Number(parts[3]), day = Number(parts[4]);
  const hour = Number(parts[5] || 0), minute = Number(parts[6] || 0), second = Number(parts[7] || 0);
  const millisecond = Number(((parts[8] || "") + "000").slice(0, 3));
  const zone = parts[9];
  const calendar = new Date(0);
  calendar.setUTCFullYear(year, month - 1, day);
  let valid = month >= 1 && month <= 12 && day >= 1 && calendar.getUTCDate() === day && calendar.getUTCMonth() === month - 1
    && hour < 24 && minute < 60 && second < 60;
  let offset = 0;
  if (zone && zone.toLowerCase() !== "z") {
    const digits = zone.slice(1).replace(":", "");
    const hours = Number(digits.slice(0, 2)), minutes = Number(digits.slice(2) || 0);
    valid = valid && hours <= 14 && minutes < 60;
    offset = (zone[0] === "-" ? -1 : 1) * (hours * 60 + minutes);
  }
  if (!valid) throw new Error(zh ? "没有这个日期或时间" : "No such date or time");
  if (zone) {
    calendar.setUTCHours(hour, minute - offset, second, millisecond);
    return calendar.getTime();
  }
  const local = new Date(2000, 0, 1);
  local.setFullYear(year, month - 1, day);
  local.setHours(hour, minute, second, millisecond);
  return local.getTime();
}

function run(input, context) {
  const zh = !!context && context.language === "zh";
  let text = input.trim();
  let inMilliseconds = false;
  const head = /^(?:ms(?=\s|$)|毫秒)\s*/i.exec(text);
  if (head) {
    inMilliseconds = true;
    text = text.slice(head[0].length);
  }
  if (/^-?\d+$/.test(text)) return fromDigits(text, zh);
  const time = text ? toMilliseconds(text, zh) : Date.now();
  return String(inMilliseconds ? time : Math.floor(time / 1000));
}
