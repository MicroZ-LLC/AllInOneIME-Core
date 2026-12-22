const FULL = ["ABCDEFGHIJKLMNOPQRSTUVWXYZ", "abcdefghijklmnopqrstuvwxyz", "0123456789", "!#$%&*+-=?@^_"];
const SIMPLE = ["ABCDEFGHJKLMNPQRSTUVWXYZ", "abcdefghijkmnopqrstuvwxyz", "23456789"];

function run(input, context) {
  const zh = !!context && context.language === "zh";
  let length = null, sets = FULL;
  for (const word of input.trim().toLowerCase().split(/\s+/)) {
    if (!word) continue;
    if (word === "simple" || word === "简单") sets = SIMPLE;
    else if (word === "words" || word === "单词") throw new Error(zh ? "不提供单词密码" : "Word passwords aren't offered");
    else if (/^[0-9]+$/.test(word) && length === null && Number(word) >= 8 && Number(word) <= 64) length = Number(word);
    else throw new Error(zh ? "用法：@password [8–64] [简单]" : "Usage: @password [8–64] [simple]");
  }
  length = length || 20;

  const random = context && context.random;
  let used = 0;
  function below(limit) {
    const fair = 256 - 256 % limit;
    for (;;) {
      if (!random || used >= random.length) throw new Error(zh ? "没有可用的安全随机数" : "No secure random bytes");
      const byte = random[used++];
      if (byte < fair) return byte % limit;
    }
  }
  const pick = set => set[below(set.length)];

  const all = sets.join("");
  const characters = sets.map(pick);
  while (characters.length < length) characters.push(pick(all));
  for (let i = characters.length - 1; i > 0; i--) {
    const j = below(i + 1);
    const other = characters[i];
    characters[i] = characters[j];
    characters[j] = other;
  }
  return characters.join("");
}
