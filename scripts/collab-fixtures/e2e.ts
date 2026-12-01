// A Hocuspocus server holding one doc built by the editor codec, plus a
// "web editor" that types into it with the real HocuspocusProvider.
import "./dom";
import * as Y from "yjs";
import { Hocuspocus } from "@hocuspocus/server";
import crossws from "crossws/adapters/bun";
import { HocuspocusProvider, HocuspocusProviderWebsocket } from "@hocuspocus/provider";
import { createDocumentCodec } from "@multica/views/editor/schema/codec";

const codec = createDocumentCodec({});
const NAME = "doc:0c3a1b2e-0000-4000-8000-000000000001";
const port = Number(process.argv[2] ?? 18095);
let iosChanges = 0;
const hocuspocus = new Hocuspocus({
  quiet: true,
  async onAuthenticate({ token }) {
    const parsed = JSON.parse(token);
    if (parsed.ticket === "deny") throw new Error("nope");
    return { who: parsed.ticket, epoch: parsed.epoch };
  },
  async onLoadDocument() {
    const doc = codec.createYDoc("# Live doc\n\nStarting text.");
    doc.getMap("meta").set("epoch", "epoch-e2e");
    return Y.encodeStateAsUpdate(doc);
  },
  async onChange({ context, update }) {
    if (context?.who === "ios") { iosChanges++; console.log("IOS CHANGED THE DOC", update.length); }
  },
  async onConnect({ requestParameters }) { console.log("connect", String(requestParameters)); },
  async onAwarenessUpdate({ states }) { console.log("awareness", JSON.stringify([...states.values()].map((s: any) => s.user?.name))); },
});
const ws = crossws({
  hooks: {
    open: (peer: any) => {
      const socket = {
        get readyState() { return peer._closed ? 3 : 1; },
        send: (data: any) => peer.send(data),
        close: (code?: number, reason?: string) => { peer._closed = true; peer.close(code, reason); },
        ping: () => {},
        on: () => {},
      };
      peer._h = hocuspocus.handleConnection(socket as any, peer.request);
    },
    message: (peer: any, message: any) => peer._h?.handleMessage(message.uint8Array()),
    close: (peer: any, event: any) => { peer._closed = true; peer._h?.handleClose({ code: event.code, reason: event.reason }); },
  },
});
Bun.serve({
  port,
  websocket: ws.websocket,
  fetch(request, server) {
    if (request.headers.get("upgrade") === "websocket") return ws.handleUpgrade(request, server);
    return new Response("ok");
  },
});
console.log("listening", port);

const socket = new HocuspocusProviderWebsocket({ url: `ws://127.0.0.1:${port}/collab` });
const ydoc = new Y.Doc();
const provider = new HocuspocusProvider({ websocketProvider: socket, name: NAME, document: ydoc, token: JSON.stringify({ ticket: "web" }) });
provider.attach();
provider.awareness!.setLocalStateField("user", { name: "Web Editor", id: "u-web", kind: "member", color: "#db2777" });
provider.awareness!.setLocalStateField("cursor", { head: 1 });
let n = 0;
setInterval(() => {
  if (!provider.synced) return;
  n++;
  const md = codec.ydocToMarkdown(ydoc) + `\n\nEdit number ${n} by **web**.`;
  codec.applyJSON(ydoc, codec.parse(md));
  // y-prosemirror style character typing too
  const frag = ydoc.getXmlFragment("default");
  const p = frag.get(1) as Y.XmlElement;
  const t = p.get(0) as Y.XmlText;
  ydoc.transact(() => t.insert(t.length, " +"));
  console.log("edit", n, "iosChanges", iosChanges);
}, 700);
