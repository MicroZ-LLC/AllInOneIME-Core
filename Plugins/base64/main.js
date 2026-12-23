const ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

function utf8Bytes(text) {
  const bytes = [];
  for (const character of text) {
    let code = character.codePointAt(0);
    if (code >= 0xd800 && code <= 0xdfff) code = 0xfffd;
    if (code < 0x80) bytes.push(code);
    else if (code < 0x800) bytes.push(0xc0 | code >> 6, 0x80 | code & 63);
    else if (code < 0x10000) bytes.push(0xe0 | code >> 12, 0x80 | code >> 6 & 63, 0x80 | code & 63);
    else bytes.push(0xf0 | code >> 18, 0x80 | code >> 12 & 63, 0x80 | code >> 6 & 63, 0x80 | code & 63);
  }
  return bytes;
}

function utf8Text(bytes) {
  const out = [];
  let i = 0;
  while (i < bytes.length) {
    const first = bytes[i];
    const length = first < 0x80 ? 1 : first >= 0xc2 && first < 0xe0 ? 2 : first >= 0xe0 && first < 0xf0 ? 3
      : first >= 0xf0 && first < 0xf5 ? 4 : 0;
    if (!length || i + length > bytes.length) return null;
    let code = length === 1 ? first : first & (0x7f >> length);
    for (let j = 1; j < length; j++) {
      if ((bytes[i + j] & 0xc0) !== 0x80) return null;
      code = code << 6 | bytes[i + j] & 63;
    }
    if (length === 3 && (code < 0x800 || code >= 0xd800 && code <= 0xdfff)) return null;
    if (length === 4 && (code < 0x10000 || code > 0x10ffff)) return null;
    out.push(String.fromCodePoint(code));
    i += length;
  }
  return out.join("");
}

function encode(text) {
  const bytes = utf8Bytes(text);
  const out = [];
  for (let i = 0; i < bytes.length; i += 3) {
    const group = bytes[i] << 16 | (bytes[i + 1] || 0) << 8 | (bytes[i + 2] || 0);
    const count = Math.min(3, bytes.length - i) + 1;
    for (let j = 0; j < 4; j++) out.push(j < count ? ALPHABET[group >> (18 - 6 * j) & 63] : "=");
  }
  return out.join("");
}

function decode(text) {
  const compact = text.replace(/\s+/g, "").replace(/-/g, "+").replace(/_/g, "/");
  const parts = /^([A-Za-z0-9+\/]*)(={0,2})$/.exec(compact);
  if (!parts || !parts[1] || parts[1].length % 4 === 1 || parts[2] && compact.length % 4 !== 0) return undefined;
  const bytes = [];
  let buffer = 0, bits = 0;
  for (const c of parts[1]) {
    buffer = (buffer << 6 | ALPHABET.indexOf(c)) & 0xffffff;
    bits += 6;
    if (bits >= 8) {
      bits -= 8;
      bytes.push(buffer >> bits & 255);
    }
  }
  return utf8Text(bytes);
}

function run(input, context) {
  const zh = !!context && context.language === "zh";
  const usage = zh ? "用法：@base64 [解码] 文字" : "Usage: @base64 [decode] text";
  const text = input.trim();
  const head = /^(?:(?:decode|d)(?=\s|$)|解码)\s*/i.exec(text);
  if (!head) {
    if (!text) throw new Error(usage);
    return encode(text);
  }
  const rest = text.slice(head[0].length);
  if (!rest) throw new Error(usage);
  const decoded = decode(rest);
  if (decoded === undefined) throw new Error(zh ? "不是有效的 Base64" : "Not valid Base64");
  if (decoded === null) throw new Error(zh ? "解码结果不是 UTF-8 文字" : "The decoded bytes aren't UTF-8 text");
  return decoded;
}
