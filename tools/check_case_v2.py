# Проверка дела v2 по DATA_MODEL_V2 §6.1 (структура) и §6.2 (проходимость). Временная, на Python: пока в игре нет загрузчика v2 (план, шаг 2).
# Запуск: python3 tools/check_case_v2.py cases/blue_siren.json
import json, re, sys
ID = re.compile(r'^[a-z][a-z0-9_]*$')
EMO = {"calm","neutral","nervous","scared","sad","angry","controlled","contemptuous","confused","guilty","pleased"}
errs, warns = [], []
STEPS = ["relaxed","wary","wound_up","on_edge","breakdown"]
STEPS_COMPOSURE = ("iron","firm","medium","fragile")
ALLOWED = {"relaxed":["calm","neutral","controlled","contemptuous","sad","guilty","pleased"],
           "wary":["neutral","controlled","nervous","calm","contemptuous","sad","angry","confused","guilty","pleased"],
           "wound_up":["nervous","controlled","angry","neutral","contemptuous","sad","scared","confused","guilty","pleased"],
           "on_edge":["nervous","angry","scared","controlled","contemptuous","sad","confused","guilty"],
           "breakdown":["angry","scared","sad","nervous","controlled","contemptuous","confused","guilty"]}
def E(m): errs.append(m)
def W(m): warns.append(m)

def tmin(s):
    m = re.fullmatch(r'(?:(\d+) )?(\d{2}):(\d{2})', s or "")
    if not m: E(f"bad time {s!r}"); return 0
    d = int(m.group(1) or 1); h, mi = int(m.group(2)), int(m.group(3))
    if d < 1 or h > 23 or mi > 59: E(f"bad time {s!r}")
    return (d-1)*1440 + h*60 + mi

c = json.load(open(sys.argv[1], encoding="utf-8"))
if c.get("schema_version") != 2: E("schema_version")
if c.get("language", "ru") != "ru": E("language")
for k in ["id","title","briefing","time_window","starting_character_id","characters","evidence","finale"]:
    if k not in c: E("missing "+k)
inv = c.get("investigator")
if not isinstance(inv, dict): E("missing investigator")
else:
    if inv.get("gender") not in ("male","female"): E("investigator gender")
    if not str(inv.get("description","")).strip(): E("investigator description")
    if "name" in inv and not isinstance(inv["name"], str): E("investigator name")
if "world" in c and not isinstance(c["world"], str): E("world")
if not str(c.get("world","")).strip(): W("нет world: фона мира для разговоров не о деле (DATA_MODEL §2.1)")
T1, T2 = tmin(c["time_window"]["start"]), tmin(c["time_window"]["end"])
if not T1 < T2: E("window")
ids = {}
def reg(i, kind, owner=None):
    if not isinstance(i,str) or not ID.match(i): E(f"bad id {i}")
    if i in ids: E(f"dup id {i}")
    ids[i] = (kind, owner)

statements = {}   # id -> (char, kind, from, to)
elem = {}         # element id -> dict(kind, char, from,to, parent place, parent activity)
chars = {ch["id"]: ch for ch in c["characters"]}
for ch in c["characters"]:
    reg(ch["id"], "character")
    for k in ["name","gender","role","biography","appearance","behavior","dialogue_goal","speech_style","starting_emotion","attitude_to_investigator","profanity","voice"]:
        if k not in ch: E(f"{ch['id']} missing {k}")
    if ch["gender"] not in ("male","female"): E("gender")
    if ch["starting_emotion"] not in EMO: E(f"{ch['id']} emotion")
    if ch["profanity"] not in ("never","sometimes","often"): E("profanity")
    sts = ch.get("stories", [])
    if not isinstance(sts, list): E(f"{ch['id']} stories"); sts = []
    if not sts: W(f"{ch['id']}: нет stories для разговоров не о деле (DATA_MODEL §2.2)")
    for s_ in sts:
        if not isinstance(s_, dict): E(f"{ch['id']} story"); continue
        reg(s_.get("id"), "story", ch["id"])
        for k in ("topic","text"):
            if not (isinstance(s_.get(k),str) and s_[k].strip()): E(f"{ch['id']} story {s_.get('id')} {k}")
        if re.search(r'\d{1,2}:\d{2}', str(s_.get("text",""))): W(f"{s_.get('id')}: время в истории — истории не должны задевать вечер дела")
    if len(sts) > 8 or sum(len(str(s_.get("text",""))) for s_ in sts if isinstance(s_, dict)) > 2000: W(f"{ch['id']}: историй больше 8 или длиннее 2000 символов — промпт растёт")
    # типаж и напряжение — DATA_MODEL_V2 §2.2.2
    tp = ch.get("temperament", {})
    if not isinstance(tp, dict): E(f"{ch['id']} temperament"); tp = {}
    if tp.get("composure","medium") not in STEPS_COMPOSURE: E(f"{ch['id']} composure")
    st = tp.get("start","relaxed")
    if st not in STEPS[:4]: E(f"{ch['id']} temperament.start")
    if tp.get("exposure","breaks") not in ("breaks","relieved"): E(f"{ch['id']} exposure")
    for t in tp.get("sore_topics", []):
        reg(t.get("id"), "sore_topic", ch["id"])
        if not (isinstance(t.get("text"),str) and t["text"].strip()): E(f"{ch['id']} sore_topic text")
        if t.get("strength") not in ("strong","very_strong"): E(f"{ch['id']} sore_topic strength")
    if len(tp.get("sore_topics", [])) > 4: W(f"{ch['id']} больше четырёх больных тем")
    for k, v in tp.get("signs", {}).items():
        if k not in STEPS or not (isinstance(v,str) and v.strip()): E(f"{ch['id']} signs {k}")
    if "quiet_breakdown" in tp and not (isinstance(tp["quiet_breakdown"],str) and tp["quiet_breakdown"].strip()): E(f"{ch['id']} quiet_breakdown")
    if ch["starting_emotion"] not in ALLOWED.get(st, []): W(f"{ch['id']} starting_emotion {ch['starting_emotion']} недопустима на ступени {st}")
    tv = ch["voice"].get("tts_voice","")
    if tv and not re.fullmatch(r'[A-Za-z]{2,32}', tv): E("tts_voice")
    rel = [r["character_id"] for r in ch.get("relationships",[])]
    if ch["id"] in rel or len(rel)!=len(set(rel)): E(f"{ch['id']} relationships")
    prev = T1 - 1; prev_end = None
    for p in ch.get("timeline",[]):
        reg(p["id"],"place",ch["id"]); f,t = tmin(p["from"]), tmin(p["to"])
        if not (T1<=f<t<=T2): E(f"{p['id']} out of window/order")
        if prev_end is not None and f < prev_end: E(f"{p['id']} overlaps")
        prev_end = t
        elem[p["id"]] = dict(kind="place",char=ch["id"],f=f,t=t)
        statements[p["id"]] = (ch["id"],"place",f,t,p["place"],p.get("notebook_important",True))
        ae = None
        for a in p.get("activities",[]):
            reg(a["id"],"activity",ch["id"]); af,at = tmin(a["from"]), tmin(a["to"])
            if not (f<=af<at<=t): E(f"{a['id']} outside place")
            if ae is not None and af < ae: E(f"{a['id']} overlaps")
            ae = at
            elem[a["id"]] = dict(kind="activity",char=ch["id"],f=af,t=at,place=p["id"])
            statements[a["id"]] = (ch["id"],"activity",af,at,a["text"],a.get("notebook_important",True))
            pe = None
            for e in a.get("events",[]):
                reg(e["id"],"event",ch["id"]); et = tmin(e["time"])
                if not (af<=et<=at): E(f"{e['id']} outside activity")
                if pe is not None and et < pe: E(f"{e['id']} order")
                pe = et
                elem[e["id"]] = dict(kind="event",char=ch["id"],f=et,t=et,place=p["id"],act=a["id"])
                statements[e["id"]] = (ch["id"],"event",et,et,e["text"],e.get("notebook_important",True))
    for fct in ch.get("facts",[]):
        reg(fct["id"],"fact",ch["id"]); elem[fct["id"]] = dict(kind="fact",char=ch["id"])
        statements[fct["id"]] = (ch["id"],"fact",None,None,fct["text"],fct.get("notebook_important",True))

def coverage(layer, chid):
    tg = layer["target"]; ty = tg["type"]; out = set()
    for i in tg["ids"]:
        e = elem.get(i)
        if not e or e["char"]!=chid: E(f"{layer['id']} target {i} not own"); continue
        if e["kind"] != ty: E(f"{layer['id']} target kind {e['kind']}!={ty}")
        out.add(i)
        for j,x in elem.items():
            if x["char"]!=chid: continue
            if ty=="place" and (x.get("place")==i): out.add(j)
            if ty=="activity" and x.get("act")==i: out.add(j)
    if ty in ("event","fact") and len(tg["ids"])!=1: E(f"{layer['id']} must have one id")
    if ty=="activity":
        pl = {elem[i]["place"] for i in tg["ids"] if i in elem}
        if len(pl)!=1: E(f"{layer['id']} activities of different places")
    return out

layers = {}   # id -> dict(char, parent, cov, lock, layer)
def walk(lst, chid, parent, pcov):
    for L in lst:
        reg(L["id"],"layer",chid)
        cov = coverage(L, chid)
        if pcov is not None and not cov <= pcov: E(f"{L['id']} coverage outside parent")
        ty = L["target"]["type"]; lg = L["legend"]
        if ty in ("event","fact"):
            if not (("text" in lg) ^ (lg.get("hide") is True)): E(f"{L['id']} legend form")
        elif ty=="activity":
            if "text" not in lg: E(f"{L['id']} legend needs text")
        elif ty=="place":
            if "text" not in lg or "place" not in lg: E(f"{L['id']} legend needs place+text")
        if ty in ("activity","place"):
            seen=set()
            for ie in L.get("inner_events",[]):
                if ie["event_id"] not in cov or elem[ie["event_id"]]["kind"]!="event": E(f"{L['id']} inner {ie['event_id']}")
                if ie["event_id"] in seen: E("dup inner")
                seen.add(ie["event_id"])
                if sum(k in ie for k in ("keep","hide","text"))!=1: E(f"{L['id']} inner form")
                if "text" in ie: statements[f"{L['id']}/{ie['event_id']}"]=(chid,"event",elem[ie['event_id']]['f'],None,ie["text"],True)
        elif L.get("inner_events"): E(f"{L['id']} inner_events on {ty}")
        if not (lg.get("hide") is True): statements[L["id"]] = (chid,"legend",None,None,lg.get("text"),True)
        if "break_note" in L and not L["break_note"].strip(): E("break_note empty")
        layers[L["id"]] = dict(char=chid,parent=parent,cov=cov,lock=L["lock"],L=L)
        if L["lock"] is None and L.get("sub_layers"): E(f"{L['id']} sublayers under null lock")
        walk(L.get("sub_layers",[]), chid, L["id"], cov)
for ch in c["characters"]:
    walk(ch.get("layers",[]), ch["id"], None, None)
# overlaps only ancestor-descendant
def anc(a):
    r=[]; p=layers[a]["parent"]
    while p: r.append(p); p=layers[p]["parent"]
    return r
ll=list(layers)
for i,a in enumerate(ll):
    for b in ll[i+1:]:
        if layers[a]["char"]==layers[b]["char"] and layers[a]["cov"]&layers[b]["cov"] and a not in anc(b) and b not in anc(a):
            E(f"layers {a},{b} overlap")

ev_ids = {}
for e in c["evidence"]:
    reg(e["id"],"evidence"); ev_ids[e["id"]]=e
    if e["type"] not in ("document","item","place"): E("ev type")
    if e.get("holder_fact") and elem.get(e["holder_fact"],{}).get("kind")!="fact": E(f"{e['id']} holder not fact")
    if "open_condition" in e: E(f"{e['id']}: open_condition отложено (диздок §11), в v2 не поддерживается")
    for m in e.get("time_marks",[]):
        if not m.get("label"): E("label")
        if "time" in m:
            if not T1<=tmin(m["time"])<=T2: E(f"{e['id']} mark out")
        else:
            a,b=tmin(m["from"]),tmin(m["to"])
            if not (T1<=a<=b<=T2): E(f"{e['id']} mark range")
hf=[e["holder_fact"] for e in c["evidence"] if e.get("holder_fact")]
if len(hf)!=len(set(hf)): E("two evidence one fact")
if not any(not e.get("holder_fact") for e in c["evidence"]): E("no starting evidence")

for lid,x in layers.items():
    if x["lock"] is None: continue
    if not x["lock"]: E("empty lock")
    shows={}
    for way in x["lock"]:
        if not way: E("empty way")
        for cnd in way:
            if "evidence" in cnd:
                if cnd["evidence"] not in ev_ids: E(f"{lid} lock ev {cnd['evidence']}")
                rs=cnd.get("require_show",False)
                if shows.setdefault(cnd["evidence"],rs)!=rs: E(f"{lid} require_show differs")
            else:
                s=cnd["statement"]
                if s not in statements: E(f"{lid} lock statement {s} missing/hidden-legend")
                elif statements[s][0]==x["char"]: E(f"{lid} lock statement own")

pairs=set()
for k in c.get("conflicts",[]):
    reg(k["id"],"conflict")
    sides=[k["a"],k["b"]]
    kinds=[]
    for s in sides:
        if s in statements: kinds.append(("s",statements[s][0]))
        elif s in ev_ids: kinds.append(("e",None))
        else: E(f"{k['id']} side {s}")
    if len(kinds)==2:
        if all(t=="e" for t,_ in kinds): E(f"{k['id']} no statement")
        if all(t=="s" for t,_ in kinds) and kinds[0][1]==kinds[1][1]: E(f"{k['id']} same char")
    fs=frozenset(sides)
    if fs in pairs: E("dup conflict")
    pairs.add(fs)
fi=c["finale"]
if fi["killer_id"] not in chars: E("killer")
for k in ("motive_options","method_options"):
    if len(fi[k])<2 or sum(1 for o in fi[k] if o.get("correct"))!=1: E(k)
shorts=[ch.get("name_forms",{}).get("short",ch["name"]) for ch in c["characters"]]
if len(shorts)!=len(set(shorts)): E("short names")
if c["starting_character_id"] not in chars: E("start char")

# ── проходимость §6.2 ──
removed=set(); keys={ch:set() for ch in chars}  # keys per character (presented to them)
def active(lid):
    if lid in removed: return False
    p=layers[lid]["parent"]
    while p:
        if p not in removed: return False
        p=layers[p]["parent"]
    return True
def visible_statements():
    vis=set()
    for s,(ch,kind,*_) in statements.items():
        base=s.split("/")[0]
        if s in layers:  # legend
            if active(s): vis.add(s)
            continue
        if "/" in s:
            lid,evid=s.split("/")
            if active(lid): vis.add(s)
            continue
        # truth element: covered by any non-removed layer? -> hidden if covered by active layer or by any layer not yet removed
        cov=[l for l,x in layers.items() if s in x["cov"] and l not in removed]
        if not cov: vis.add(s); continue
        # covered by active layer: check keep
        top=[l for l in cov if active(l)]
        if top:
            L=layers[top[0]]["L"]
            if elem[s]["kind"]=="event" and L["target"]["type"] in ("activity","place"):
                ie={i["event_id"]:i for i in L.get("inner_events",[])}
                if s in ie and ie[s].get("keep"): vis.add(s)
                elif s not in ie and L.get("events_default","hide")=="keep": vis.add(s)
    return vis
heard=set(); opened={e["id"] for e in c["evidence"] if not e.get("holder_fact")}
order=[]
for it in range(100):
    ch_any=False
    vis=visible_statements()
    new=vis-heard
    if new: heard|=new; ch_any=True
    for e in c["evidence"]:
        if e["id"] in opened: continue
        if e.get("holder_fact") and e["holder_fact"] in vis: opened.add(e["id"]); ch_any=True; order.append("ev:"+e["id"])
    allkeys={f"evidence:{x}" for x in opened}|{f"statement:{s}" for s in heard}
    for lid,x in layers.items():
        if lid in removed or x["lock"] is None or not active(lid): continue
        for way in x["lock"]:
            need={("evidence:"+w["evidence"]) if "evidence" in w else ("statement:"+w["statement"]) for w in way}
            if need<=allkeys:
                removed.add(lid); ch_any=True; order.append("removed:"+lid); break
    if not ch_any: break
for lid,x in layers.items():
    if x["lock"] is not None and lid not in removed: E(f"замок недостижим: {lid}")
for e in c["evidence"]:
    if e["id"] not in opened: E(f"улика недостижима: {e['id']}")
for k in c.get("conflicts",[]):
    for s in (k["a"],k["b"]):
        if s in statements and s not in heard: E(f"показание из конфликта недоступно: {s}")
for e in c["evidence"]:
    if re.search(r'\d{1,2}:\d{2}', e["full_text"]) and not e.get("time_marks"): W(f"{e['id']}: время в тексте, но нет time_marks")
used={w.get("evidence") for x in layers.values() if x["lock"] for way in x["lock"] for w in way}|{k["a"] for k in c["conflicts"]}|{k["b"] for k in c["conflicts"]}
for e in c["evidence"]:
    if e["id"] not in used and e.get("holder_fact"): W(f"{e['id']}: открываемая улика не используется в замках/конфликтах")
print("ERRORS:", len(errs)); [print("  -",x) for x in errs]
print("WARNINGS:", len(warns)); [print("  -",x) for x in warns]
print("порядок прохождения (модель):", " → ".join(order))
print(f"персонажей {len(chars)}, слоёв {len(layers)}, улик {len(ev_ids)}, конфликтов {len(c.get('conflicts',[]))}, показаний {len(statements)}")
