const MAX_COUNT = 20;

function run(input, context) {
  const zh = !!context && context.language === "zh";
  let version = 4, count = null, upper = false;
  for (const word of input.trim().toLowerCase().split(/\s+/)) {
    if (!word) continue;
    if (word === "upper" || word === "大写") upper = true;
    else if (word === "v4") version = 4;
    else if (word === "v7") version = 7;
    else if (/^[0-9]+$/.test(word) && count === null && Number(word) >= 1 && Number(word) <= MAX_COUNT) count = Number(word);
    else throw new Error(zh ? "用法：@uuid [1–20] [v7] [大写]" : "Usage: @uuid [1–20] [v7] [upper]");
  }

  const random = context && context.random;
  let used = 0;
  function nextByte() {
    if (!random || used >= random.length) throw new Error(zh ? "没有可用的安全随机数" : "No secure random bytes");
    return random[used++];
  }

  function uuid() {
    const bytes = [];
    if (version === 7) {
      let time = Date.now();
      for (let i = 5; i >= 0; i--) {
        bytes[i] = time % 256;
        time = Math.floor(time / 256);
      }
    }
    while (bytes.length < 16) bytes.push(nextByte());
    bytes[6] = version << 4 | bytes[6] & 15;
    bytes[8] = 128 | bytes[8] & 63;
    const hex = bytes.map(b => (b < 16 ? "0" : "") + b.toString(16)).join("");
    return [hex.slice(0, 8), hex.slice(8, 12), hex.slice(12, 16), hex.slice(16, 20), hex.slice(20)].join("-");
  }

  const list = [];
  for (let i = 0; i < (count || 1); i++) list.push(uuid());
  const text = list.join("\n");
  return upper ? text.toUpperCase() : text;
}
