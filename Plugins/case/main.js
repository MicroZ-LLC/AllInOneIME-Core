const MODES = {
  upper: "upper", "大写": "upper",
  lower: "lower", "小写": "lower",
  title: "title", "标题": "title",
  sentence: "sentence", "句首": "sentence",
  camel: "camel", "驼峰": "camel", "小驼峰": "camel",
  pascal: "pascal", "大驼峰": "pascal", "帕斯卡": "pascal",
  snake: "snake", "蛇形": "snake", "下划线": "snake",
  kebab: "kebab", "短横线": "kebab", "中划线": "kebab", "连字符": "kebab",
  constant: "constant", "常量": "constant",
};

function splitCaseChanges(word) {
  return word
    .replace(/([\p{Ll}\p{N}])(\p{Lu})/gu, "$1 $2")
    .replace(/(\p{Lu})(\p{Lu}(?!s(?!\p{Ll}))\p{Ll})/gu, "$1 $2")
    .split(" ");
}

function words(line) {
  const out = [];
  for (const chunk of line.split(/[\s_\-]+/)) {
    if (chunk) for (const word of splitCaseChanges(chunk)) out.push(word);
  }
  return out;
}

function capitalize(word) {
  return word.toLowerCase().replace(/(?<![\p{L}\p{N}'’])\p{L}/u, c => c.toUpperCase());
}

function isAcronym(word) {
  return /\p{Lu}.*\p{Lu}/u.test(word) && !/\p{Ll}/u.test(word.replace(/s$/, ""));
}

function convertLine(line, mode) {
  if (mode === "upper") return line.toUpperCase();
  if (mode === "lower") return line.toLowerCase();
  const list = words(line);
  const mixed = /\p{Ll}/u.test(line);
  const keep = word => mixed && isAcronym(word);
  if (mode === "title") return list.map(w => keep(w) ? w : capitalize(w)).join(" ");
  if (mode === "sentence") {
    let starts = true;
    return list.map(w => {
      let out = keep(w) ? w : (starts ? capitalize(w) : w.toLowerCase());
      if (/^i(['’]|$)/.test(out)) out = "I" + out.slice(1);
      starts = /[.!?。！？]["'”’)]*$/.test(w);
      return out;
    }).join(" ");
  }
  if (mode === "camel") return list.map((w, i) => i === 0 ? w.toLowerCase() : capitalize(w)).join("");
  if (mode === "pascal") return list.map(capitalize).join("");
  if (mode === "snake") return list.join("_").toLowerCase();
  if (mode === "kebab") return list.join("-").toLowerCase();
  return list.join("_").toUpperCase();
}

function run(input, context) {
  let text = input.trim();
  let mode = "title";
  const head = /^(\S+)(?:\s+|$)/.exec(text);
  if (head && Object.prototype.hasOwnProperty.call(MODES, head[1].toLowerCase())) {
    mode = MODES[head[1].toLowerCase()];
    text = text.slice(head[0].length);
  }
  if (!text) {
    throw new Error(context && context.language === "zh"
      ? "用法：@case [大写|小写|标题|驼峰|蛇形…] 文字"
      : "Usage: @case [upper|lower|title|camel|snake…] text");
  }
  return text.split(/\r?\n/).map(line => convertLine(line, mode)).join("\n");
}
