import { JSDOM } from "jsdom"; import fs from "fs";
const d=new URL("../AGShell/Web/", import.meta.url).pathname;
const dict=JSON.parse(fs.readFileSync(d+"zh-Hant.json","utf8"));
const dom=new JSDOM(`<body><div class="app"><div class="approval"><code>ls</code><button><span>Allow</span></button><button>Deny</button></div><a class="conv"><span>Running</span></a></div></body>`,{url:"https://antigravity.static.usercontent.goog/web/x/",runScripts:"outside-only"});
const w=dom.window; w.__AGSHELL={dict:dict.dict,patterns:dict.patterns}; w.eval(fs.readFileSync(d+"translate.js","utf8"));
w.__AGSOURCE_RULES={name:"t",version:"1",frame:{hostSuffix:"usercontent.goog"},ready:".app",composer:{},
 conversations:{list:".conv",fields:{status:{selector:":self",map:{running:"running"},default:"idle"}}},
 approvals:{list:".approval",match:"allow",actions:{allow:{selector:"button",match:"^allow"},deny:{selector:"button",match:"^deny"}}}};
const out=[]; w.__agsourceSink=m=>out.push(m); w.eval(fs.readFileSync(d+"agsource.js","utf8"));
await new Promise(r=>setTimeout(r,80));
const s=[...out].reverse().find(m=>m.type==="snapshot");
console.log("buttons:", [...w.document.querySelectorAll("button")].map(b=>b.textContent).join(","));
console.log("actions:", JSON.stringify(s.approvals[0]?.actions), "status:", s.conversations[0].status);
let hit=""; w.document.querySelectorAll("button")[1].addEventListener("click",()=>hit="deny");
w.__agsource.run({type:"itemAction",list:"approvals",index:0,action:"deny"}); console.log("clicked:",hit);
const ok = s.approvals[0]?.actions?.length === 2 && s.conversations[0].status === "running" && hit === "deny";
if (!ok) { console.log("翻譯＋介面源 組合測試失敗"); process.exit(1); }
console.log("翻譯＋介面源 組合測試通過");
