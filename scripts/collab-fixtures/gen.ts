// Generates byte fixtures for the Swift Yjs / Hocuspocus codec from the real
// yjs, y-protocols, lib0 and the Multica editor codec.
import "./dom";
import * as Y from "yjs";
import * as encoding from "lib0/encoding";
import * as awarenessProtocol from "y-protocols/awareness";
import * as syncProtocol from "y-protocols/sync";
import { createDocumentCodec } from "@multica/views/editor/schema/codec";
import { writeFileSync } from "node:fs";

const codec = createDocumentCodec({});
const hex = (u: Uint8Array) => Buffer.from(u).toString("hex");

/** ProseMirror JSON without null attrs / empty attrs, adjacent same-mark text merged, marks sorted. */
function normalize(node: any): any {
  const out: any = { type: node.type };
  if (node.attrs) {
    const attrs: any = {};
    for (const [k, v] of Object.entries(node.attrs)) if (v !== null && v !== undefined) attrs[k] = v;
    if (Object.keys(attrs).length) out.attrs = attrs;
  }
  if (node.type === "text") {
    out.text = node.text;
    if (node.marks?.length) {
      out.marks = node.marks
        .map((m: any) => normalize(m))
        .sort((a: any, b: any) => (a.type < b.type ? -1 : a.type > b.type ? 1 : 0));
    }
  }
  if (node.content?.length) {
    const content: any[] = [];
    for (const child of node.content.map(normalize)) {
      const last = content[content.length - 1];
      if (last && last.type === "text" && child.type === "text" && JSON.stringify(last.marks) === JSON.stringify(child.marks)) {
        last.text += child.text;
      } else content.push(child);
    }
    out.content = content;
  }
  return out;
}

function withEpoch(doc: Y.Doc, epoch: string) {
  doc.getMap("meta").set("epoch", epoch);
}

function newDoc(clientID: number, gc = true) {
  const d = new Y.Doc({ gc });
  d.clientID = clientID;
  return d;
}

function recorder(doc: Y.Doc) {
  const updates: Uint8Array[] = [];
  doc.on("update", (u: Uint8Array) => updates.push(u));
  return updates;
}

function expectation(doc: Y.Doc) {
  const sv = Y.decodeStateVector(Y.encodeStateVector(doc));
  return {
    json: normalize(codec.ydocToJSON(doc)),
    markdown: codec.ydocToMarkdown(doc),
    epoch: doc.getMap("meta").get("epoch") ?? null,
    stateVector: Object.fromEntries([...sv.entries()].map(([k, v]) => [String(k), v])),
  };
}

const RICH = `# Title

Some **bold**, *italic*, \`code\`, ~~gone~~ and [a link](https://example.com) with ==marked==.
Line two after a soft break.  
Hard break before this.

## Lists

- one
- two
   - nested

1. first
2. second

- [ ] todo
- [x] done

> quoted text
> more

\`\`\`swift
let x = 1
\`\`\`

---

![alt text](https://cdn.example.com/a.png)

| A | B |
| --- | --- |
| 1 | 2 |

Ping [@Ann](mention://member/123) about [MUL-1](mention://issue/abc). Emoji 👋🏽 and ünïcode.

$$
x^2
$$

!file[report.pdf](https://cdn.example.com/report.pdf)
`;

const cases: any[] = [];

// 1. A whole document as the server loads it from Markdown.
{
  const src = codec.createYDoc(RICH);
  withEpoch(src, "epoch-rich");
  const doc = newDoc(1);
  Y.applyUpdate(doc, Y.encodeStateAsUpdate(src));
  cases.push({ name: "rich", updates: [hex(Y.encodeStateAsUpdate(src))], ...expectation(doc) });
}

// 2. Two server-side writes merged concurrently (codec.applyJSON, as agents' writes are).
const BASE = `# Plan

First paragraph stays.

Second paragraph will change.

- alpha
- beta

Closing words.`;
function concurrentCase(name: string, order: "bc" | "cb") {
  const a = codec.createYDoc(BASE);
  withEpoch(a, "epoch-base");
  const base = Y.encodeStateAsUpdate(a);
  const b = newDoc(1001);
  const c = newDoc(2002);
  Y.applyUpdate(b, base);
  Y.applyUpdate(c, base);
  const ub = recorder(b);
  const uc = recorder(c);
  codec.applyJSON(b, codec.parse(BASE.replace("Second paragraph will change.", "Second paragraph was **rewritten** by B.").replace("- beta", "- beta\n- gamma")));
  codec.applyJSON(c, codec.parse(BASE.replace("First paragraph stays.", "First paragraph stays, C added this.").replace("Closing words.", "")));
  const final = newDoc(9);
  Y.applyUpdate(final, base);
  for (const u of ub) Y.applyUpdate(final, u);
  for (const u of uc) Y.applyUpdate(final, u);
  const updates = [base, ...(order === "bc" ? [...ub, ...uc] : [...uc, ...ub])];
  cases.push({ name, updates: updates.map(hex), ...expectation(final) });
}
concurrentCase("concurrent-bc", "bc");
concurrentCase("concurrent-cb", "cb");

// 3. Character-level typing by two editors at the same spot, delivered out of order.
{
  const a = newDoc(5);
  const frag = a.getXmlFragment("default");
  const p = new Y.XmlElement("paragraph");
  frag.insert(0, [p]);
  const t = new Y.XmlText();
  p.insert(0, [t]);
  t.insert(0, "Hello world");
  withEpoch(a, "epoch-typing");
  const base = Y.encodeStateAsUpdate(a);
  const b = newDoc(300);
  const c = newDoc(200);
  Y.applyUpdate(b, base);
  Y.applyUpdate(c, base);
  const ub = recorder(b);
  const uc = recorder(c);
  const tb = (b.getXmlFragment("default").get(0) as Y.XmlElement).get(0) as Y.XmlText;
  const tc = (c.getXmlFragment("default").get(0) as Y.XmlElement).get(0) as Y.XmlText;
  tb.insert(6, "brave ");
  tc.insert(6, "cruel ");
  tb.format(0, 5, { bold: {} });
  tc.delete(12, 5); // "world"
  // B sees C's changes, then types after them.
  for (const u of uc) Y.applyUpdate(b, u);
  tb.insert(tb.length, "!");
  tb.insert(0, "Oh, ", { italic: {} });
  // A new heading block from C and a removed paragraph from B.
  const ch = new Y.XmlElement("heading");
  ch.setAttribute("level", 2 as any);
  const cht = new Y.XmlText();
  ch.insert(0, [cht]);
  cht.insert(0, "Added by C");
  c.getXmlFragment("default").insert(1, [ch]);
  const p2 = new Y.XmlElement("paragraph");
  const p2t = new Y.XmlText();
  p2.insert(0, [p2t]);
  p2t.insert(0, "temporary");
  b.getXmlFragment("default").insert(1, [p2]);
  b.getXmlFragment("default").delete(1, 1);
  const final = newDoc(9);
  Y.applyUpdate(final, base);
  for (const u of [...ub, ...uc]) Y.applyUpdate(final, u);
  // Deliver: base, B's later updates first (they depend on C's), then C, then B's early ones.
  const delivery = [base, ...ub.slice(2), ...uc, ...ub.slice(0, 2)];
  cases.push({ name: "typing-out-of-order", updates: delivery.map(hex), ...expectation(final) });
  // The same edits merged into one update with Y.mergeUpdates, and a duplicate.
  const merged = Y.mergeUpdates([...uc, ...ub]);
  cases.push({ name: "typing-merged", updates: [base, merged, merged].map(hex), ...expectation(final) });
}

// 4. Garbage-collected deletions: deleted blocks and text in a saved state.
{
  const a = codec.createYDoc(BASE);
  withEpoch(a, "epoch-gc");
  const frag = a.getXmlFragment("default");
  frag.delete(1, 1); // "First paragraph stays."
  const list = frag.get(2) as Y.XmlElement; // bulletList (after deletion indices shift)
  void list;
  const closing = frag.get(frag.length - 1) as Y.XmlElement;
  const text = closing.get(0) as Y.XmlText;
  text.delete(0, 8);
  const doc = newDoc(1);
  Y.applyUpdate(doc, Y.encodeStateAsUpdate(a));
  cases.push({ name: "gc-state", updates: [hex(Y.encodeStateAsUpdate(a))], ...expectation(doc) });
}

// 5. A partial update the client already holds part of (reconnect overlap).
{
  const a = codec.createYDoc(BASE);
  withEpoch(a, "epoch-overlap");
  const first = Y.encodeStateAsUpdate(a);
  const frag = a.getXmlFragment("default");
  const t = (frag.get(0) as Y.XmlElement).get(0) as Y.XmlText;
  t.insert(t.length, " (draft)");
  const second = Y.encodeStateAsUpdate(a);
  const doc = newDoc(1);
  Y.applyUpdate(doc, second);
  cases.push({ name: "overlap", updates: [hex(first), hex(second), hex(second)], ...expectation(doc) });
}

// 6. Updates with a gap, merged into one with Skip structs, then the gap filled.
{
  const a = newDoc(77);
  const ups = recorder(a);
  withEpoch(a, "epoch-skip");
  const frag = a.getXmlFragment("default");
  const p = new Y.XmlElement("paragraph");
  const t = new Y.XmlText();
  p.insert(0, [t]);
  frag.insert(0, [p]);
  t.insert(0, "one");
  t.insert(3, " two");
  t.insert(7, " three");
  // ups: epoch, paragraph, "one", " two", " three"
  const merged = Y.mergeUpdates([ups[0], ups[1], ups[2], ups[4]]);
  const doc = newDoc(1);
  for (const u of ups) Y.applyUpdate(doc, u);
  cases.push({ name: "skip-gap", updates: [hex(merged), hex(ups[3])], ...expectation(doc) });
}

// 7. Map overwrite semantics (attribute changed twice, concurrently).
{
  const a = newDoc(10);
  const frag = a.getXmlFragment("default");
  const h = new Y.XmlElement("heading");
  h.setAttribute("level", 1 as any);
  const t = new Y.XmlText();
  h.insert(0, [t]);
  t.insert(0, "Heading");
  frag.insert(0, [h]);
  withEpoch(a, "epoch-map");
  const base = Y.encodeStateAsUpdate(a);
  const b = newDoc(11);
  const c = newDoc(12);
  Y.applyUpdate(b, base);
  Y.applyUpdate(c, base);
  const ub = recorder(b);
  const uc = recorder(c);
  (b.getXmlFragment("default").get(0) as Y.XmlElement).setAttribute("level", 2 as any);
  (c.getXmlFragment("default").get(0) as Y.XmlElement).setAttribute("level", 3 as any);
  const final = newDoc(9);
  Y.applyUpdate(final, base);
  for (const u of [...uc, ...ub]) Y.applyUpdate(final, u);
  cases.push({ name: "map-conflict", updates: [base, ...ub, ...uc].map(hex), ...expectation(final) });
}

// 8. Randomized concurrent editing by three clients, delivered shuffled.
function fuzzCase(name: string, seed: number, rounds: number) {
  let state = seed;
  const rand = () => ((state = (state * 1103515245 + 12345) % 2147483648) / 2147483648);
  const pick = (n: number) => Math.floor(rand() * n);
  const origin = newDoc(1);
  const ofrag = origin.getXmlFragment("default");
  for (let i = 0; i < 3; i++) {
    const p = new Y.XmlElement("paragraph");
    const t = new Y.XmlText();
    p.insert(0, [t]);
    ofrag.insert(i, [p]);
    t.insert(0, `Paragraph ${i} text`);
  }
  withEpoch(origin, "epoch-" + name);
  const base = Y.encodeStateAsUpdate(origin);
  const docs = [newDoc(100 + seed), newDoc(50 + seed), newDoc(75 + seed)];
  const all: Uint8Array[] = [];
  for (const d of docs) {
    Y.applyUpdate(d, base);
    d.on("update", (u: Uint8Array) => all.push(u));
  }
  const words = ["a", "bb", "ccc", " ", "é", "👋", "xyz "];
  for (let r = 0; r < rounds; r++) {
    const d = docs[pick(3)];
    const frag = d.getXmlFragment("default");
    const op = pick(10);
    if (frag.length === 0 || op === 0) {
      const p = new Y.XmlElement(pick(2) ? "paragraph" : "heading");
      if (p.nodeName === "heading") p.setAttribute("level", (1 + pick(3)) as any);
      const t = new Y.XmlText();
      p.insert(0, [t]);
      frag.insert(pick(frag.length + 1), [p]);
      t.insert(0, words[pick(words.length)]);
    } else if (op === 1 && frag.length > 1) {
      frag.delete(pick(frag.length), 1);
    } else {
      const el = frag.get(pick(frag.length)) as Y.XmlElement;
      const t = el.get(0) as Y.XmlText | undefined;
      if (!t) continue;
      const len = t.length;
      if (op < 6 || len === 0) {
        const attrs = pick(3) === 0 ? { bold: {} } : pick(3) === 0 ? { italic: {} } : undefined;
        t.insert(pick(len + 1), words[pick(words.length)], attrs as any);
      } else if (op < 8) {
        const at = pick(len);
        t.delete(at, Math.min(1 + pick(4), len - at));
      } else {
        const at = pick(len);
        t.format(at, Math.min(1 + pick(5), len - at), pick(2) ? { bold: {} } : { bold: null });
      }
    }
    // Sometimes two clients sync with each other.
    if (pick(4) === 0) {
      const a = docs[pick(3)];
      const b = docs[pick(3)];
      Y.applyUpdate(b, Y.encodeStateAsUpdate(a, Y.encodeStateVector(b)));
    }
  }
  const final = newDoc(9);
  Y.applyUpdate(final, base);
  for (const u of all) Y.applyUpdate(final, u);
  for (let i = all.length - 1; i > 0; i--) {
    const j = pick(i + 1);
    [all[i], all[j]] = [all[j], all[i]];
  }
  cases.push({ name, updates: [base, ...all].map(hex), ...expectation(final) });
}
fuzzCase("fuzz-1", 7, 200);
fuzzCase("fuzz-2", 42, 400);

// ---- lib0 primitives -------------------------------------------------------
const enc = (f: (e: encoding.Encoder) => void) => {
  const e = encoding.createEncoder();
  f(e);
  return hex(encoding.toUint8Array(e));
};
const varUints = [0, 1, 127, 128, 300, 16383, 16384, 2 ** 32 - 1, 2 ** 53 - 1].map((v) => ({ value: v, hex: enc((e) => encoding.writeVarUint(e, v)) }));
const varInts = [0, 1, -1, 63, 64, -63, -64, -65, 8191, 1000000, -(2 ** 31)].map((v) => ({ value: v, hex: enc((e) => encoding.writeVarInt(e, v)) }));
const strings = ["", "hello", "héllo 👋🏽", "doc:0c3a1b2e-0000-4000-8000-000000000001"].map((v) => ({ value: v, hex: enc((e) => encoding.writeVarString(e, v)) }));
const anys = [
  { label: "undefined", json: null, value: undefined },
  { label: "null", json: null, value: null },
  { label: "int", json: 42, value: 42 },
  { label: "negative", json: -7, value: -7 },
  { label: "float32", json: 1.5, value: 1.5 },
  { label: "float64", json: 3.14159, value: 3.14159 },
  { label: "large", json: 2 ** 40, value: 2 ** 40 },
  { label: "true", json: true, value: true },
  { label: "false", json: false, value: false },
  { label: "string", json: "s👋", value: "s👋" },
  { label: "object", json: { a: 1, b: [1, "x", null], c: { d: false } }, value: { a: 1, b: [1, "x", null], c: { d: false } } },
  { label: "empty", json: {}, value: {} },
].map((v) => ({ label: v.label, json: v.json, hex: enc((e) => encoding.writeAny(e, v.value as any)) }));

// ---- Hocuspocus / y-protocols messages ------------------------------------------
const NAME = "doc:0c3a1b2e-0000-4000-8000-000000000001";
const svDoc = newDoc(4242);
svDoc.getMap("meta").set("epoch", "e");
const m = (f: (e: encoding.Encoder) => void) => enc((e) => { encoding.writeVarString(e, NAME); f(e); });
const awarenessDoc = newDoc(31337);
const awareness = new awarenessProtocol.Awareness(awarenessDoc);
awareness.setLocalState({ user: { name: "Ann", color: "#2563eb", id: "u-1", kind: "member" } });
clearInterval((awareness as any)._checkInterval);
const awarenessUpdate = awarenessProtocol.encodeAwarenessUpdate(awareness, [31337]);
const removal = (() => {
  awareness.setLocalState(null);
  return awarenessProtocol.encodeAwarenessUpdate(awareness, [31337]);
})();
const messages = {
  name: NAME,
  auth: m((e) => { encoding.writeVarUint(e, 2); encoding.writeVarUint(e, 0); encoding.writeVarString(e, "{\"ticket\":\"t.s\"}"); encoding.writeVarString(e, "multica-ios"); }),
  authenticatedReadWrite: m((e) => { encoding.writeVarUint(e, 2); encoding.writeVarUint(e, 2); encoding.writeVarString(e, "read-write"); }),
  authenticatedReadOnly: m((e) => { encoding.writeVarUint(e, 2); encoding.writeVarUint(e, 2); encoding.writeVarString(e, "readonly"); }),
  permissionDenied: m((e) => { encoding.writeVarUint(e, 2); encoding.writeVarUint(e, 1); encoding.writeVarString(e, "permission-denied"); }),
  tokenRequest: m((e) => { encoding.writeVarUint(e, 2); encoding.writeVarUint(e, 0); }),
  syncStep1: m((e) => { encoding.writeVarUint(e, 0); syncProtocol.writeSyncStep1(e, svDoc); }),
  syncStep1StateVector: Object.fromEntries([...Y.decodeStateVector(Y.encodeStateVector(svDoc)).entries()].map(([k, v]) => [String(k), v])),
  emptySyncStep2: m((e) => { encoding.writeVarUint(e, 0); syncProtocol.writeSyncStep2(e, new Y.Doc(), Y.encodeStateVector(svDoc)); }),
  syncReplyStep2: m((e) => { encoding.writeVarUint(e, 4); syncProtocol.writeSyncStep2(e, svDoc, new Uint8Array([0])); }),
  syncReplyStep2Update: hex(Y.encodeStateAsUpdate(svDoc)),
  update: m((e) => { encoding.writeVarUint(e, 0); syncProtocol.writeUpdate(e, Y.encodeStateAsUpdate(svDoc)); }),
  awareness: m((e) => { encoding.writeVarUint(e, 1); encoding.writeVarUint8Array(e, awarenessUpdate); }),
  awarenessRemoval: m((e) => { encoding.writeVarUint(e, 1); encoding.writeVarUint8Array(e, removal); }),
  queryAwareness: m((e) => { encoding.writeVarUint(e, 3); }),
  syncStatus: m((e) => { encoding.writeVarUint(e, 8); encoding.writeVarUint(e, 1); }),
  close: m((e) => { encoding.writeVarUint(e, 7); encoding.writeVarString(e, "document-reset"); }),
  stateless: m((e) => { encoding.writeVarUint(e, 5); encoding.writeVarString(e, "{\"x\":1}"); }),
};

writeFileSync(process.argv[2], JSON.stringify({ cases, lib0: { varUints, varInts, strings, anys }, messages }, null, 1) + "\n");
console.log("wrote", cases.length, "cases");
