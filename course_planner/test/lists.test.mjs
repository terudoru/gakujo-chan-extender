import test from "node:test";
import assert from "node:assert/strict";
import { fileURLToPath } from "node:url";
import React, { useRef } from "react";
import { renderToStaticMarkup } from "react-dom/server";
import { createServer } from "vite";

function findElement(node, predicate) {
  if (Array.isArray(node)) {
    for (const child of node) {
      const match = findElement(child, predicate);
      if (match) return match;
    }
  } else if (React.isValidElement(node)) {
    if (predicate(node.props)) return node;
    return findElement(node.props.children, predicate);
  }
  return null;
}

test("confirming a list deletion after a storage reload cannot delete the fallback list", async (t) => {
  const vite = await createServer({
    root: fileURLToPath(new URL("..", import.meta.url)),
    configFile: false,
    server: { middlewareMode: true, watch: null },
    optimizeDeps: { noDiscovery: true },
    appType: "custom",
    logLevel: "silent",
  });
  t.after(() => vite.close());
  const { Lists } = await vite.ssrLoadModule("/src/Lists.jsx");
  const lists = ["A", "B", "C"].map((name) => ({ id: name, name, codes: [] }));
  const reloaded = { lists: [lists[0], lists[2]] };
  let confirm;

  function Harness() {
    const opened = useRef(false);
    const view = Lists({
      state: opened.current ? reloaded : { lists },
      activeId: "B",
      async mutate(update) {
        update(reloaded);
        return true;
      },
    });
    if (!opened.current) {
      opened.current = true;
      findElement(view, (props) => props.children === "リストを削除").props.onClick();
    } else {
      confirm = findElement(view, (props) => props.label === "削除する").props.onClick;
    }
    return view;
  }

  const html = renderToStaticMarkup(React.createElement(Harness));
  assert.match(html, /<h2>A<\/h2>/);
  await confirm();
  assert.deepEqual(reloaded.lists.map((list) => list.id), ["A", "C"]);
  assert.match(html, /「B」を削除します/);

  for (const changed of [
    { ...lists[1], name: "Renamed" },
    { ...lists[1], codes: ["12345"] },
  ]) {
    reloaded.lists = [lists[0], changed, lists[2]];
    await assert.rejects(confirm(), /リストが更新されました/);
    assert.deepEqual(reloaded.lists, [lists[0], changed, lists[2]]);
  }
  reloaded.lists = [...lists];
  await confirm();
  assert.deepEqual(reloaded.lists, [lists[0], lists[2]]);
});
