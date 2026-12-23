const MAX_DEPTH = 200;
const SPACE = /[ \t\r\n]*/y;
const PLAIN = /[^"\\\u0000-\u001f]*/y;
const ESCAPE = /\\(?:["\\\/bfnrt]|u[0-9a-fA-F]{4})/y;
const SCALAR = /-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?|true|false|null/y;

function format(text, compact, zh) {
  let at = 0;
  const out = [];

  function fail(zhWhat, enWhat, position) {
    const before = text.slice(0, position === undefined ? at : position).split("\n");
    const line = before.length;
    const column = Array.from(before[before.length - 1]).length + 1;
    throw new Error(zh ? "JSON 无效：第 " + line + " 行第 " + column + " 列，" + zhWhat
      : "Invalid JSON at line " + line + ", column " + column + ": " + enWhat);
  }

  function match(pattern) {
    pattern.lastIndex = at;
    const found = pattern.exec(text);
    if (!found) return null;
    at = pattern.lastIndex;
    return found[0];
  }

  function string() {
    const start = at;
    at += 1;
    for (;;) {
      match(PLAIN);
      const c = text[at];
      if (c === '"') break;
      if (c === undefined) fail("应为结束引号 \"", "expected a closing \"");
      if (c !== "\\") fail("字符串里的控制字符应写成转义", "expected an escape instead of a control character");
      if (match(ESCAPE) === null) fail("应为有效的转义", "expected a valid escape");
    }
    at += 1;
    out.push(text.slice(start, at));
  }

  function newline(depth) {
    if (!compact) out.push("\n" + "  ".repeat(depth));
  }

  function container(close, depth) {
    if (depth >= MAX_DEPTH) fail("嵌套太深（最多 " + MAX_DEPTH + " 层）", "expected at most " + MAX_DEPTH + " levels of nesting");
    const isObject = close === "}";
    out.push(text[at]);
    at += 1;
    match(SPACE);
    if (text[at] === close) {
      out.push(close);
      at += 1;
      return;
    }
    for (;;) {
      newline(depth + 1);
      if (isObject) {
        if (text[at] !== '"') fail("应为双引号括起的键名", "expected a key in double quotes");
        string();
        match(SPACE);
        if (text[at] !== ":") fail("应为 ':'", "expected ':'");
        at += 1;
        out.push(compact ? ":" : ": ");
        match(SPACE);
      }
      value(depth + 1);
      match(SPACE);
      if (text[at] === ",") {
        out.push(",");
        at += 1;
        match(SPACE);
      } else if (text[at] === close) {
        newline(depth);
        out.push(close);
        at += 1;
        return;
      } else {
        fail("应为 ',' 或 '" + close + "'", "expected ',' or '" + close + "'");
      }
    }
  }

  function value(depth) {
    const c = text[at];
    if (c === "{") return container("}", depth);
    if (c === "[") return container("]", depth);
    if (c === '"') return string();
    const scalar = match(SCALAR);
    if (scalar === null) fail("应为一个值", "expected a value");
    out.push(scalar);
  }

  match(SPACE);
  value(0);
  match(SPACE);
  if (at < text.length) fail("应在此结束", "expected the end of the text");
  return out.join("");
}

function run(input, context) {
  const zh = !!context && context.language === "zh";
  let text = input.trim();
  let compact = false;
  const head = /^(min(?=\s|$)|压缩)\s*/i.exec(text);
  if (head) {
    compact = true;
    text = text.slice(head[0].length);
  }
  if (!text) throw new Error(zh ? "用法：@json [压缩] {\"a\":1}" : "Usage: @json [min] {\"a\":1}");
  return format(text, compact, zh);
}
