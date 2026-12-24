// Shared by the browser tests: a stand-in for the extension API and a hand that paints.

/// Gives every page of the context the API the toolbar uses. `answer(message)` replies to
/// dictionary and storage requests; `stored` is the extension's own storage.
export async function provideAPI(context, { answer, stored }) {
  await context.exposeFunction("answerNative", (message) => answer(message));
  await context.exposeFunction("answerStorage", (verb, value) => {
    if (verb === "get") return stored.has(value) ? { [value]: stored.get(value) } : {};
    if (verb === "set") for (const [key, each] of Object.entries(value)) stored.set(key, each);
    if (verb === "remove") stored.delete(value);
  });
  await context.addInitScript(() => {
    const storage = (verb) => (value) => window.answerStorage(verb, value);
    window.browser = {
      runtime: {
        sendMessage: async ({ nativeAction, payload }) =>
          nativeAction && window.answerNative({ action: nativeAction, ...payload }),
        onMessage: { addListener() {} }
      },
      storage: { local: { get: storage("get"), set: storage("set"), remove: storage("remove") } }
    };
  });
}

/// Where the nth occurrence of `word` is on screen; it may span several elements' text nodes.
export function boxOf(page, selector, word, nth = 0) {
  return page.evaluate(([selector, word, nth]) => {
    const walker = document.createTreeWalker(document.querySelector(selector), NodeFilter.SHOW_TEXT);
    while (walker.nextNode()) {
      for (let i = -1; (i = walker.currentNode.nodeValue.indexOf(word, i + 1)) >= 0;) {
        if (nth-- > 0) continue;
        const range = document.createRange();
        range.setStart(walker.currentNode, i);
        range.setEnd(walker.currentNode, i + word.length);
        const box = range.getBoundingClientRect();
        return { left: box.left, right: box.right, y: (box.top + box.bottom) / 2 };
      }
    }
    throw new Error(`"${word}" is not in ${selector}`);
  }, [selector, word, nth]);
}

export async function drag(page, from, to) {
  await page.mouse.move(from.x, from.y);
  await page.mouse.down();
  await page.mouse.move(to.x, to.y, { steps: 8 });
  await page.mouse.up();
}

export async function paint(page, selector, word, nth) {
  const box = await boxOf(page, selector, word, nth);
  await drag(page, { x: box.left + 1, y: box.y }, { x: box.right - 1, y: box.y });
}

export const pen = (page) => page.locator("[data-action=toggle-paint]").click();
export const card = (page) => page.locator(".popover").innerText({ timeout: 5000 });
export const marks = (page) => page.locator("mark").allInnerTexts();
