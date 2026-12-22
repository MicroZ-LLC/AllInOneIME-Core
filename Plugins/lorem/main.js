const OPENING = "lorem ipsum dolor sit amet consectetur adipiscing elit".split(" ");
const LATIN = ("sed do eiusmod tempor incididunt ut labore et dolore magna aliqua enim ad minim veniam quis nostrud "
  + "exercitation ullamco laboris nisi aliquip ex ea commodo consequat duis aute irure in reprehenderit voluptate velit "
  + "esse cillum eu fugiat nulla pariatur excepteur sint occaecat cupidatat non proident sunt culpa qui officia "
  + "deserunt mollit anim id est laborum").split(" ");
const LENGTHS = [8, 11, 7, 13, 9, 10, 12];
const CHINESE = [
  "这是一段用来占位的文字。",
  "它只是为了让版面看起来完整。",
  "正式内容确定以后，请把这里换掉。",
  "排版时可以借它观察字号与行距。",
  "每一句话都没有特别的含义。",
  "读到这里，不必在意写了什么。",
  "标题、正文和留白需要彼此配合。",
  "段落的长短会影响阅读的节奏。",
  "清晨的光线落在安静的桌面上。",
  "窗外的树叶随着微风轻轻摆动。",
  "一页纸上可以安排图片和说明。",
  "等到定稿时，再逐字核对一遍。",
];
const PER_PARAGRAPH = 5;
const LIMITS = { paragraphs: 10, sentences: 100, words: 1000 };
const UNITS = {
  paragraph: "paragraphs", paragraphs: "paragraphs", "段": "paragraphs",
  sentence: "sentences", sentences: "sentences", "句": "sentences",
  word: "words", words: "words", "词": "words", "个词": "words", "字": "words", "个字": "words",
};

function latin() {
  let taken = 0, made = 0;
  function word() {
    const i = taken++;
    return i < OPENING.length ? OPENING[i] : LATIN[(i - OPENING.length) % LATIN.length];
  }
  function finish(list) {
    const text = list.join(" ");
    return text.charAt(0).toUpperCase() + text.slice(1) + ".";
  }
  return {
    sentence() {
      const length = LENGTHS[made++ % LENGTHS.length];
      const list = [];
      for (let i = 0; i < length; i++) list.push(word());
      if (made === 1) list[4] += ",";
      return finish(list);
    },
    words(count) {
      const list = [];
      for (let i = 0; i < count; i++) list.push(word());
      return finish(list);
    },
    gap: " ",
  };
}

function chinese() {
  let made = 0;
  const sentence = () => CHINESE[made++ % CHINESE.length];
  return {
    sentence,
    words(count) {
      const characters = [];
      let letters = 0;
      while (letters < count) {
        for (const c of sentence()) {
          if (letters === count) break;
          characters.push(c);
          if (!/[，。、]/.test(c)) letters++;
        }
      }
      return characters.join("").replace(/[，。、]$/, "") + "。";
    },
    gap: "",
  };
}

function run(input, context) {
  const zh = !!context && context.language === "zh";
  const usage = zh ? "用法：@lorem [中文] [段数 1–10 | 5句 | 30词]" : "Usage: @lorem [zh] [paragraphs 1–10 | 3 sentences | 20 words]";
  let text = input.trim().toLowerCase();
  let source = latin;
  text = text.replace(/(^|\s)(zh|中文)(?=\s|\d|$)/, () => {
    source = chinese;
    return " ";
  }).trim();
  let count = 1, unit = "paragraphs";
  if (text) {
    const parts = /^(\d+)\s*(\S*)$/.exec(text);
    const name = parts && (parts[2] || "paragraphs");
    unit = parts && Object.prototype.hasOwnProperty.call(UNITS, name) ? UNITS[name] : null;
    count = parts ? Number(parts[1]) : 0;
    if (!unit || count < 1 || count > LIMITS[unit]) throw new Error(usage);
  }
  const maker = source();
  if (unit === "words") return maker.words(count);
  const sentences = n => {
    const list = [];
    for (let i = 0; i < n; i++) list.push(maker.sentence());
    return list.join(maker.gap);
  };
  if (unit === "sentences") return sentences(count);
  const paragraphs = [];
  for (let i = 0; i < count; i++) paragraphs.push(sentences(PER_PARAGRAPH));
  return paragraphs.join("\n\n");
}
