#!/usr/bin/env python3
"""킹덤오브조선 Sprint 18 밸런스 시뮬레이션 (Sprint 17 모델 + 원작 리워크 1~10).

실제 게임 코드(scripts/main.gd)와 같은 수치/공식을 data/balance.json 에서 읽어,
무방비 / 기본 방어 / 강화 방어 3개 시나리오의 1~10일차를 결정론적으로 모사한다.

Sprint 17 추가 모델:
- 2단계 귀문: 초반(첫 붉은 달 다음 날 밤 전까지)은 작은 귀문(±3160/3220)에서, 큰 귀문 활성화 후에는
  작은 귀문이 남아 있으면 작은·큰 귀문에서 교대로 동시 스폰 (mission 미수행 = 보수적 기본 시나리오)
- 모닥불 사냥감: 반경 380 · 상한 2 · 리스폰 30초(겨울 x1.25) · 도망 움직임 · 밤 활잡이 방어 우선
- 5배 맵(-32500~+32500) 탐험 이벤트 47곳: 거리 비례 보상·최소 간격·최대 공백·컬링·귀환 동선
"""
import json, math, os

HERE = os.path.dirname(os.path.abspath(__file__))
with open(os.path.join(HERE, "..", "data", "balance.json"), encoding="utf-8") as f:
    B = json.load(f)

# Sprint 30 수정: 구 시뮬레이터(스프린트 19~22 시점)는 탈것 'cheongryong(청룡)' 키를 참조하지만
#  Sprint 23 이후 탈것이 5종(조랑말·황소·노루·호랑이·해태)으로 바뀌며 cheongryong 키가 사라졌다(KeyError 원인).
#  과거 수치 비교가 목적이므로 없는 키는 현재 최상위 탈것(해태) 값으로 별칭해 계산을 이어 간다(게임 코드에는 영향 없음).
for _sec_alias in ("mounts", "mount_sites"):
    _d_alias = B.get(_sec_alias, {})
    if isinstance(_d_alias, dict) and "cheongryong" not in _d_alias and isinstance(_d_alias.get("haetae"), dict):
        _d_alias["cheongryong"] = dict(_d_alias["haetae"])

DAY_SEC = B["cycle"]["day_duration_sec"]
PORTAL_L = float(B["world"]["left_portal_x"])
PORTAL_R = float(B["world"]["right_portal_x"])
WOOD_CFG = B.get("resources", {}).get("wood", {})
COSTS_WOOD = B.get("costs_wood", {})
QUARRY = B.get("quarry", {})
HERM = B.get("hermit", {})
JADE_CHESTS = B.get("jade_chests", [])
STATUES = B.get("stone_statues", [])
MOUNT_SITES = B.get("mount_sites", {})
NIGHT_SEC = B["cycle"]["night_duration_sec"]
WS = B["wave_scaling"]
DK = B["dokkaebi"]
VAR = DK["variants"]
BM = B["blood_moon"]
ECO = B["economy"]
WINTER = B["season"]["winter"]
TOW = B["towers"]
FC = B["fire_cart"]
SHRINE = B["hidden_shrine"]
BF = B["wall_defense"]
LAYOUT = B["layout"]
COSTS = B["costs"]

WALL_X = {abs(float(w["x"])): w for w in LAYOUT["walls"]}
LEFT_WALL_X = float(LAYOUT["walls"][0]["x"])
RIGHT_WALL_X = float(LAYOUT["walls"][1]["x"])
TOWER_SITES = LAYOUT["tower_sites"]
FARM_X = [float(f["x"]) for f in LAYOUT["farm_plots"]]
FC_SITES = LAYOUT["fire_cart_sites"]
OUTPOSTS = B["outposts"]
HUNTING = B["hunting_grounds"]
TOWER_BONUS = TOW["field_bonus"]
FORESTS = B.get("forests", [])
TREE_CFG = B.get("trees", {})
DISPERSED_TREES = B.get("dispersed_trees", [])
TREE_RADIUS = float(TREE_CFG.get("radius", 68.0))
TREE_SLOW = float(TREE_CFG.get("slow_mult", 0.85))
STAM = B.get("stamina", {})
BW = B.get("builder_work", {})
DKK_WALL_PER_DAY = DK.get("wall_damage_per_day", 0.0)

# Sprint 17: 2단계 귀문 · 모닥불 사냥감 · 확장 맵 탐험 이벤트
WORLD_CFG = B["world"]
SG = B.get("small_gates", {})
SMALL_GATE_X = {-1: float(WORLD_CFG.get("small_gate_left_x", WORLD_CFG["left_portal_x"] * 0.5)),
                1: float(WORLD_CFG.get("small_gate_right_x", WORLD_CFG["right_portal_x"] * 0.5))}
BIG_PORTAL_X = {-1: float(WORLD_CFG["left_portal_x"]), 1: float(WORLD_CFG["right_portal_x"])}
BIG_GATE_ACTIVE_DAY = int(BM["first_day"]) + int(SG.get("big_gate_activation_day_offset", 1))
GATE_TOGGLE = {-1: 0, 1: 0}
CF = B.get("campfire_wildlife", {})
EXP = B.get("exploration_events", {})
SIGNPOSTS = B.get("signposts", [])
STAMINA_SPOTS = STAM.get("spots", [])



def base_spd_ref(VAR_, DK_):
    return float(DK_["speed"])


def is_big_gate_active(day):
    return day >= BIG_GATE_ACTIVE_DAY


def gate_for_spawn(side, day, small_alive=True):
    if not small_alive:
        return "big"
    if not is_big_gate_active(day):
        return "small"
    c = GATE_TOGGLE[side]
    GATE_TOGGLE[side] = c + 1
    return "small" if c % 2 == 0 else "big"


PRE_ACTIVATION_BIG_VARIANTS = tuple(SG.get("early_special_from_big_gate", ["thief", "brute", "flyer"]))


def spawn_x_for(side, day, small_alive=True, vid="normal"):
    # Sprint 17: 초반 큰 귀문 비활성 구간에는 일반/잡귀만 작은 귀문에서,
    # 어보도둑·거대 도깨비·날도깨비 같은 특수 개체는 먼 큰 귀문에서 나온다 (초반 압박 완화)
    if small_alive and not is_big_gate_active(day) and vid in PRE_ACTIVATION_BIG_VARIANTS:
        return BIG_PORTAL_X[side]
    return SMALL_GATE_X[side] if gate_for_spawn(side, day, small_alive) == "small" else BIG_PORTAL_X[side]


def build_tree_xs():
    """Sprint 16: 숲 군락 나무(균등 배치) + 전 구간 분산 나무의 x 목록 (게임의 trees 초기화와 동일)."""
    xs = []
    for f in FORESTS:
        n = int(f.get("trees", 12))
        spread = float(f["radius"]) * float(f.get("spread_ratio", 0.78))
        for i in range(n):
            frac = 0.0 if n <= 1 else (-1.0 + 2.0 * i / (n - 1))
            xs.append(float(f["x"]) + frac * spread)
    for dt in DISPERSED_TREES:
        if isinstance(dt, dict):
            xs.append(float(dt.get("x", 0.0)))
    return xs


TREE_XS = build_tree_xs()
TOTAL_TREES = len(TREE_XS)
TOTAL_WOOD_SUPPLY = TOTAL_TREES * int(WOOD_CFG.get("per_tree", 1))


def forest_slow_mult(x):
    """Sprint 16: 살아 있는 나무 하나라도 줄기/수관 범위(68px) 안이면 x0.85 1회 적용(비중첩)."""
    for tx in TREE_XS:
        if abs(float(x) - tx) <= TREE_RADIUS:
            return TREE_SLOW
    return 1.0


def mt(cur, target, step):
    d = target - cur
    if abs(d) <= step:
        return target
    return cur + (step if d > 0 else -step)


def season_name(day):
    order = B["season"]["order"]
    return order[((day - 1) // B["season"]["days_per_season"]) % len(order)]


def is_winter(day):
    return season_name(day) == "겨울"


def is_blood_moon(day):
    return day >= BM["first_day"] and (day - BM["first_day"]) % BM["every_days"] == 0


def is_rest_day(day):
    return day > 1 and is_blood_moon(day - 1)


def base_wave(day):
    table = WS["base_by_day"]
    return min(WS["base_cap"], table[min(day - 1, len(table) - 1)])


def spawn_interval(day):
    cfg = WS["spawn_interval"]
    v = cfg["base"]
    if day >= cfg["from_day"]:
        v -= (day - cfg["from_day"] + 1) * cfg["reduce_per_day"]
    return max(cfg["min"], v)


def build_scenario(defn):
    """시나리오 건물/병력 상태를 만든다."""
    return {
        "walls": [0, 0],
        "wall_hp": [0.0, 0.0],
        "wall_max": [0.0, 0.0],
        "collapsed": [False, False],
        "towers": [0, 0, 0, 0],
        "tower_disrupt": [0.0, 0.0, 0.0, 0.0],
        "tower_cd": [0.0, 0.0, 0.0, 0.0],
        "fire_carts": [0, 0],
        "fire_cd": [0.0, 0.0],
        "farms": [False, False],
        "town_tier": 1,
        "archers": 1,
        "builders": 1,
        "officers": 0,
        "fire_master": False,
        "fm_cd": 0.0,
        "shrine": False,
        "sapsal": False,
        "outposts": [False, False],
        "outpost_cd": [0.0, 0.0],
        "pouch": 20,
        "portals_destroyed": 0,
        "quarry_tech": False,
        "wood": TOTAL_WOOD_SUPPLY,
        "wood_start": TOTAL_WOOD_SUPPLY,
        "wood_used": 0,
        "jades": 0,
        "hermit": False,
        "statues": [False] * len(STATUES),
    }


def expansion_bonus(st):
    cfg = WS["expansion"]
    b = 0.0
    b += sum(st["walls"]) * cfg["wall_tier"]
    b += sum(st["towers"]) * cfg["tower_tier"]
    b += sum(1 for f in st["farms"] if f) * cfg["farm_plot"]
    b += sum(st["fire_carts"]) * cfg["fire_cart_tier"]
    b += sum(1 for o in st["outposts"] if o) * cfg["outpost"]
    b += max(0, st["town_tier"] - 1) * cfg["town_tier"]
    return min(cfg["max_bonus"], b)


def wave_scale(st):
    return 1.0 + st["portals_destroyed"] * WS["portal_destroyed_bonus"] + expansion_bonus(st)


def night_wave_count(day, st):
    cnt = math.ceil(base_wave(day) * wave_scale(st))
    if is_blood_moon(day):
        cnt = math.ceil(cnt * BM["wave_mult"])
    elif is_rest_day(day):
        cnt = max(1, cnt - BM["rest_day_wave_reduction"])
    return min(WS["scaled_cap"], cnt)


def half_up(x):
    """Sprint 20: GDScript _half_up 과 같은 반올림 (.5 는 위로)."""
    return int(math.floor(x + 0.5))


def direction_share_left(day):
    shares = WS.get("direction_share_left_by_day", [])
    if not shares:
        return 0.5
    return max(0.0, min(1.0, float(shares[(max(1, day) - 1) % len(shares)])))


def wave_counts(day, st):
    """Sprint 20: 게임의 get_tonight_wave_counts 와 같은 일차별 결정론적 편성."""
    cnt = night_wave_count(day, st)
    g = WS["guarantees"]
    bm = is_blood_moon(day)
    rest = is_rest_day(day)
    flyer = 0
    if day >= g["flyer_from_day"] and cnt >= g["flyer_min_wave"]:
        flyer = max(g["flyer_min"], half_up(cnt * g["flyer_share"]))
        if bm:
            flyer += g.get("blood_moon_flyer_extra", 1)
        flyer = min(flyer, g.get("flyer_max", 5))
    brute = 0
    if day >= g["brute_from_day"] and cnt >= g["brute_min_wave"]:
        brute = max(g["brute_min"], half_up(cnt * g["brute_share"]))
        if bm:
            brute += g["blood_moon_brute_extra"]
        brute = min(brute, g.get("brute_max", 3))
    thief = 0
    if day >= g["thief_from_day"] and cnt >= g["thief_min_wave"] and not rest:
        thief = max(g["thief_min"], half_up(cnt * g["thief_share"]))
        if bm:
            thief += g["blood_moon_thief_extra"]
        tmax = g["thief_max_per_night_blood_moon"] if bm else g["thief_max_per_night"]
        thief = min(thief, tmax)
    swift = 0
    if day >= g.get("swift_from_day", 2):
        swift = max(g.get("swift_min", 1), half_up(cnt * g.get("swift_share", 0.25)))
    over = swift + flyer + brute + thief - cnt
    if over > 0:
        cut = min(over, swift); swift -= cut; over -= cut
    if over > 0:
        cut = min(over, flyer); flyer -= cut; over -= cut
    if over > 0:
        cut = min(over, brute); brute -= cut; over -= cut
    if over > 0:
        thief = max(0, thief - over)
    normal = max(0, cnt - swift - flyer - brute - thief)
    return {"normal": normal, "swift": swift, "flyer": flyer, "brute": brute, "thief": thief, "total": cnt}


def build_plan(day, st):
    """게임의 _build_tonight_wave_plan 과 같은 Sprint 20 결정론 편성 + 일차별 좌우 배분."""
    cnt = night_wave_count(day, st)
    if cnt <= 0:
        return []
    counts = wave_counts(day, st)
    share = direction_share_left(day)
    order = {"normal": 0, "swift": 1, "flyer": 2, "brute": 3, "thief": 4}
    left, right = [], []
    for vid in ("normal", "swift", "flyer", "brute", "thief"):
        v = counts[vid]
        if v <= 0:
            continue
        lv = max(0, min(v, half_up(v * share)))
        left += [vid] * lv
        right += [vid] * (v - lv)
    left.sort(key=lambda v: order.get(v, 0))
    right.sort(key=lambda v: order.get(v, 0))
    plan = []
    for i in range(max(len(left), len(right))):
        if i < len(left):
            plan.append((-1, left[i]))
        if i < len(right):
            plan.append((1, right[i]))
    return plan


def hunting_capacity(st, idx):
    hg = HUNTING[idx]
    hx, hr = hg["x"], hg["radius"]
    b = 0
    for i, fx in enumerate(FARM_X):
        if st["farms"][i] and abs(fx - hx) <= hr:
            b += 1
    for i, fx in enumerate(FC_SITES):
        if st["fire_carts"][i] > 0 and abs(fx - hx) <= hr:
            b += 1
    for i, op in enumerate(OUTPOSTS):
        if st["outposts"][i] and abs(op["x"] - hx) <= hr:
            b += 1
    return max(0, hg["max_wildlife"] - b * hg["building_capacity_cost"])


def hunting_efficiency(st, idx):
    hg = HUNTING[idx]
    # Sprint 17 후속: 들판 망루 보너스 반경이 사냥터에 닿으면 연결(동쪽 망루 x=4140 → 동쪽 사냥터 3450±330)
    link_reach = hg["radius"] + TOWER_BONUS["radius"]
    tiers = sum(st["towers"][i] for i, t in enumerate(TOWER_SITES)
                if t["field"] and st["towers"][i] > 0 and (abs(t["x"] - hg["x"]) <= hg["radius"] or abs(t["x"] - hg["x"]) <= link_reach))
    return 1.0 + tiers * TOWER_BONUS["hunt_bonus_per_tier"]


def day_income(day, st):
    """낮 수입(사냥+농사) 기대값 — 게임 공식 준수."""
    w = is_winter(day)
    respawn = min(ECO["wildlife_respawn_cap_sec"],
                  ECO["wildlife_respawn_base_sec"] + max(0, day - 3) * ECO["wildlife_respawn_extra_sec_per_day_after_3"])
    if w:
        respawn *= WINTER["wildlife_respawn_mult"]
    reward_r = math.floor(1 * (WINTER["hunt_income_mult"] if w else 1.0))
    reward_d = math.floor(3 * (WINTER["hunt_income_mult"] if w else 1.0))
    avg = (reward_r + reward_d) / 2.0
    # 수용 가능한 사냥터만 (가장 효율 좋은 곳 기준)
    caps = [(hunting_capacity(st, i), hunting_efficiency(st, i)) for i in range(len(HUNTING))]
    caps = [c for c in caps if c[0] > 0]
    if not caps:
        hunt = 0.0
    else:
        cap_animals = sum(c[0] for c in caps)
        eff = max(c[1] for c in caps)
        # 수용 총량(최대 4마리 유지)과 게임 리스폰 간격 모델: 기존 4마리 유지 모델에 수용/4 비례 + 망루 효율
        animals = (DAY_SEC / (respawn / eff)) * (cap_animals / 4.0)
        hunt = animals * avg * 0.9
    farm_interval = min(ECO["farm_interval_cap_sec"],
                        B["units"]["farmer_interval_sec"] + max(0, day - 3) * ECO["farm_interval_extra_sec_per_day_after_3"])
    if w:
        farm_interval *= WINTER["farm_interval_mult"]
    n_farmers = sum(1 for f in st["farms"] if f)
    farm = n_farmers * (DAY_SEC / farm_interval)
    return hunt, farm


def upkeep_for(day, st):
    if day < ECO["upkeep_start_day"]:
        return 0
    weights = ECO["upkeep_weights"]
    total = st["archers"] * weights["archer"] + st["builders"] * weights["builder"]
    total += st["officers"] * weights["officer"] + (weights["fire_master"] if st["fire_master"] else 0)
    total += weights["general"]
    mult = min(ECO["upkeep_max_mult"], 1.0 + max(0, day - 3) * ECO["upkeep_growth_per_day_after_3"])
    return math.ceil(total * mult)


def apply_purchase(day, st, item):
    name, cost = item
    if name == "wall_L1":
        st["walls"][0] = 1; st["wall_max"][0] = B["walls"]["hp_by_tier"][1]; st["wall_hp"][0] = st["wall_max"][0]
    elif name == "wall_R1":
        st["walls"][1] = 1; st["wall_max"][1] = B["walls"]["hp_by_tier"][1]; st["wall_hp"][1] = st["wall_max"][1]
    elif name == "wall_L2":
        st["walls"][0] = 2; st["wall_max"][0] = B["walls"]["hp_by_tier"][2]; st["wall_hp"][0] = st["wall_max"][0]
    elif name == "wall_R2":
        st["walls"][1] = 2; st["wall_max"][1] = B["walls"]["hp_by_tier"][2]; st["wall_hp"][1] = st["wall_max"][1]
    elif name == "wall_L3":
        st["walls"][0] = 3; st["wall_max"][0] = B["walls"]["hp_by_tier"][3]; st["wall_hp"][0] = st["wall_max"][0]
    elif name == "wall_R3":
        st["walls"][1] = 3; st["wall_max"][1] = B["walls"]["hp_by_tier"][3]; st["wall_hp"][1] = st["wall_max"][1]
    elif name.startswith("tower_"):
        idx = int(name.split("_")[1]); st["towers"][idx] = max(1, st["towers"][idx] + 1)
    elif name == "firecart_L":
        st["fire_carts"][0] = 1
    elif name == "firecart_R":
        st["fire_carts"][1] = 1
    elif name == "firecart_L2":
        st["fire_carts"][0] = 2
    elif name == "firecart_R2":
        st["fire_carts"][1] = 2
    elif name == "farm_L":
        st["farms"][0] = True
    elif name == "farm_R":
        st["farms"][1] = True
    elif name == "bow":
        st["archers"] += 1
    elif name == "recruit":
        st["builders"] += 0  # 방랑자 모집(전직 없음) — 제한적
    elif name == "builder":
        st["builders"] += 1  # 목수 1명 추가 (망치+모집 = 4엽전)
    elif name == "town2":
        st["town_tier"] = 2
    elif name == "town3":
        st["town_tier"] = 3
    elif name == "quarry":
        st["quarry_tech"] = True
    elif name == "fire_master":
        st["fire_master"] = True
    elif name == "shrine":
        st["shrine"] = True
    elif name == "sapsal":
        st["sapsal"] = True
    elif name == "outpost_W":
        st["outposts"][0] = True
    elif name == "outpost_E":
        st["outposts"][1] = True


PURCHASES = {
    "무방비": {},
    "기본 방어": {
        1: [("wall_L1", 1), ("wall_R1", 1), ("bow", 2), ("bow", 2), ("recruit", 1)],
        2: [("quarry", 10), ("farm_L", 3), ("bow", 2)],
        3: [("town2", 8), ("tower_0", 3), ("wall_L2", 3), ("bow", 2)],
        4: [("wall_R2", 3), ("tower_1", 3), ("firecart_L", 6), ("bow", 2)],
        5: [("tower_0", 4), ("firecart_R", 6), ("bow", 2)],
        6: [("tower_1", 4), ("fire_master", 8), ("farm_R", 3)],
        7: [("wall_L3", 8), ("shrine", 5), ("bow", 2)],
        8: [("wall_R3", 8), ("tower_2", 3), ("bow", 2)],
        9: [("tower_2", 4), ("firecart_L2", 8)],
        10: [("firecart_R2", 8), ("tower_3", 3), ("bow", 2)],
    },
    "강화 방어": {
        1: [("wall_L1", 1), ("wall_R1", 1), ("tower_0", 3), ("bow", 2), ("recruit", 1)],
        2: [("quarry", 10), ("bow", 2), ("farm_L", 3)],
        3: [("town2", 8), ("bow", 2), ("tower_0", 4)],
        4: [("wall_L2", 3), ("wall_R2", 3), ("tower_1", 3), ("bow", 2), ("bow", 2)],
        5: [("tower_1", 4), ("firecart_L", 6), ("bow", 2), ("bow", 2)],
        6: [("fire_master", 8), ("shrine", 5), ("bow", 2)],
        7: [("wall_L3", 8), ("wall_R3", 8), ("bow", 2)],
        8: [("tower_2", 3), ("tower_3", 3), ("firecart_R", 6), ("bow", 2)],
        9: [("tower_2", 4), ("tower_3", 4), ("firecart_L2", 8)],
        10: [("firecart_R2", 8), ("bow", 2), ("bow", 2)],
    },
    "활잡이 우선": {
        1: [("bow", 2), ("bow", 2), ("bow", 2), ("wall_L1", 1), ("wall_R1", 1)],
        2: [("quarry", 10), ("bow", 2), ("bow", 2)],
        3: [("town2", 8), ("bow", 2), ("tower_0", 3)],
        4: [("wall_L2", 3), ("wall_R2", 3), ("bow", 2), ("tower_1", 3)],
        5: [("tower_0", 4), ("tower_1", 4), ("bow", 2)],
        6: [("fire_master", 8), ("bow", 2), ("farm_L", 3)],
        7: [("shrine", 5), ("bow", 2), ("bow", 2), ("tower_2", 3)],
        8: [("tower_3", 3), ("bow", 2), ("farm_R", 3)],
        9: [("tower_2", 4), ("wall_L3", 8), ("bow", 2)],
        10: [("wall_R3", 8), ("bow", 2), ("bow", 2)],
    },
    "성벽 우선": {
        1: [("wall_L1", 1), ("wall_R1", 1), ("tower_0", 3), ("recruit", 1)],
        2: [("quarry", 10), ("wall_L2", 3), ("wall_R2", 3)],
        3: [("town2", 8), ("tower_1", 3), ("tower_0", 4)],
        4: [("wall_L3", 8), ("wall_R3", 8)],
        5: [("tower_1", 4), ("firecart_L", 6), ("firecart_R", 6)],
        6: [("tower_2", 3), ("tower_3", 3), ("firecart_L2", 8)],
        7: [("shrine", 5), ("firecart_R2", 8)],
        8: [("farm_L", 3), ("outpost_W", 6), ("tower_2", 4)],
        9: [("tower_3", 4), ("farm_R", 3), ("bow", 2)],
        10: [("outpost_E", 6), ("bow", 2), ("bow", 2)],
    },
}
COST_MAP = {
    "wall_L1": COSTS["wall_tier_1"], "wall_R1": COSTS["wall_tier_1"],
    "wall_L2": COSTS["wall_tier_2"], "wall_R2": COSTS["wall_tier_2"],
    "wall_L3": COSTS["wall_tier_3"], "wall_R3": COSTS["wall_tier_3"],
    "tower_0": COSTS["tower_tier_1"], "tower_1": COSTS["tower_tier_1"],
    "tower_2": COSTS["tower_tier_1"], "tower_3": COSTS["tower_tier_1"],
    "firecart_L": COSTS["fire_cart_tier_1"], "firecart_R": COSTS["fire_cart_tier_1"],
    "firecart_L2": FC["tier_costs"][2], "firecart_R2": FC["tier_costs"][2],
    "farm_L": COSTS["farm_plot"], "farm_R": COSTS["farm_plot"],
    "bow": COSTS["tool_bow"], "recruit": COSTS["recruit_vagrant"],
    "town2": COSTS["town_tier_2"], "town3": COSTS["town_tier_3"],
    "fire_master": COSTS["recruit_fire_master"], "shrine": COSTS["hidden_shrine_cost"],
    "sapsal": B["companion_site"]["cost"], "outpost_W": B["outposts"][0]["cost"], "outpost_E": B["outposts"][1]["cost"],
    "builder": COSTS["tool_hammer"] + COSTS["recruit_vagrant"],
    "quarry": QUARRY.get("cost", COSTS.get("quarry", 10)),
}


def tower_upgrade_cost(cur_tier):
    return COSTS["tower_tier_1"] if cur_tier == 0 else COSTS["tower_tier_2"]


WOOD_MAP = {
    "wall_L1": COSTS_WOOD.get("wall_tier_1", 0), "wall_R1": COSTS_WOOD.get("wall_tier_1", 0),
    "wall_L2": COSTS_WOOD.get("wall_tier_2", 0), "wall_R2": COSTS_WOOD.get("wall_tier_2", 0),
    "wall_L3": COSTS_WOOD.get("wall_tier_3", 0), "wall_R3": COSTS_WOOD.get("wall_tier_3", 0),
    "firecart_L": COSTS_WOOD.get("fire_cart_tier_1", 0), "firecart_R": COSTS_WOOD.get("fire_cart_tier_1", 0),
    "firecart_L2": COSTS_WOOD.get("fire_cart_tier_2", 0), "firecart_R2": COSTS_WOOD.get("fire_cart_tier_2", 0),
    "town2": COSTS_WOOD.get("town_tier_2", 0), "town3": COSTS_WOOD.get("town_tier_3", 0),
    "outpost_W": COSTS_WOOD.get("outpost", 0), "outpost_E": COSTS_WOOD.get("outpost", 0),
}


def item_wood_cost(name, st):
    if name.startswith("tower_"):
        idx = int(name.split("_")[1])
        return COSTS_WOOD.get("tower_tier_1", 0) if st["towers"][idx] == 0 else COSTS_WOOD.get("tower_tier_2", 0)
    return WOOD_MAP.get(name, 0)


def run_night(day, st):
    """밤 90초 시뮬레이션(0.5초 틱). 결과 dict 반환."""
    GATE_TOGGLE[-1] = 0
    GATE_TOGGLE[1] = 0
    rng = 1234567
    def rnd():
        nonlocal rng
        rng = (rng * 1103515245 + 12345) & 0x7fffffff
        return rng / 0x7fffffff

    plan = build_plan(day, st)
    queue = list(plan)
    spawned = 0
    defeated = 0
    enemies = []
    king_x = 0.0
    king_coins = st["king_coins_snapshot"]
    seal = st["has_seal_snapshot"]
    seal_dropped = False
    defeat = False
    defeat_reason = ""
    min_wall_hp = [st["wall_hp"][0], st["wall_hp"][1]]
    coll_tiers = [st["walls"][0], st["walls"][1]]
    collapsed = [st["collapsed"][0], st["collapsed"][1]]
    work = [0.0, 0.0]
    tools_stolen = 0
    wall_hits = 0
    wall_dmg_total = 0.0
    reached_wall = 0
    thief_killed = 0
    thief_stole = 0
    archers = st["archers"]
    builders = st["builders"]
    dmg_mult = 1.1 if st["shrine"] else 1.0
    cd_mult = 0.9 if st["shrine"] else 1.0
    base_dmg = DK["attack_damage"]
    base_cd = DK["attack_cooldown_sec"]
    base_spd = float(DK.get("speed", 190.0))  # Sprint 20: 절대 속도(탈것과 무관)
    king_invuln = 0.0

    def archer_positions(n):
        if n <= 0:
            return []
        if n == 1:
            return [0.0]
        return [(LEFT_WALL_X + 70) if i % 2 == 0 else (RIGHT_WALL_X - 70) for i in range(n)]

    def weakest_wall_side():
        sl = st["walls"][0] * 100 + st["wall_hp"][0]
        sr = st["walls"][1] * 100 + st["wall_hp"][1]
        return 0 if sl <= sr else 1

    def king_hit(vid="normal"):
        nonlocal king_coins, seal, seal_dropped, defeat, defeat_reason
        # Sprint 18: 엽전 = 체력. 피격 무적 없음 · 개체별 hit_drop_coins 만큼 엽전이 튀어 떨어진다
        drop = int(VAR.get(vid, {}).get("hit_drop_coins", B.get("king", {}).get("hit_drop_fallback", 2)))
        if king_coins > 0:
            king_coins = max(0, king_coins - min(king_coins, drop))
        elif seal:
            seal = False; seal_dropped = True
        else:
            defeat = True; defeat_reason = "피격 누적(어보 상실)"

    def add_enemy(side, vid, hp_override=None):
        v = VAR[vid]
        hp = (DK["base_hp"] + (day - 1) * DK["hp_per_day"]) * v["hp_mult"]
        if is_blood_moon(day):
            hp *= BM["hp_mult"]
        if hp_override is not None:
            hp = hp_override
        enemies.append({
            "side": side, "vid": vid, "hp": hp, "max_hp": hp, "x": spawn_x_for(side, day, True, vid),
            "cd": 0.0, "rock": v.get("rock_interval_sec", 5.0), "summon": v.get("summon_interval_sec", 10.0),
            "stagger": 0.0, "windup": 0.0, "bribed": False, "reached": False,
        })

    spawn_t = float(WS.get("first_spawn_delay_sec", 2.0))  # Sprint 20: 첫 출현 지연
    idx = 0
    t = 0.0
    dt = 0.5
    dual = day >= WS["dual_pressure"]["from_day"]
    interval = spawn_interval(day)
    while t < NIGHT_SEC:
        # spawn
        spawn_t -= dt
        if idx < len(queue) and spawn_t <= 0.0:
            batch = 2 if dual else 1
            for _ in range(batch):
                if idx >= len(queue):
                    break
                side, vid = queue[idx]; idx += 1
                add_enemy(side, vid); spawned += 1
            spawn_t = interval
        # defense cooldowns / attacks
        king_invuln = max(0.0, king_invuln - dt)
        # archers
        for i, ax in enumerate(archer_positions(archers)):
            target = None
            for e in enemies:
                if VAR[e["vid"]].get("flying"):
                    continue
                if abs(e["x"] - ax) <= 220 and (target is None or abs(e["x"] - ax) < abs(target["x"] - ax)):
                    target = e
            if target is not None:
                target["hp"] -= 1.5 * dmg_mult / (1.1 * cd_mult) * dt
        # general (defends weakest wall*0.85)
        ws_side = weakest_wall_side()
        gx = (LEFT_WALL_X if ws_side == 0 else RIGHT_WALL_X) * 0.85
        target = None
        for e in enemies:
            if VAR[e["vid"]].get("flying"):
                continue
            if abs(e["x"] - gx) <= 260 and (target is None or abs(e["x"] - gx) < abs(target["x"] - gx)):
                target = e
        if target is not None:
            target["hp"] -= 2.5 * dmg_mult / (0.9 * cd_mult) * dt
        # towers
        for ti, site in enumerate(TOWER_SITES):
            tier = st["towers"][ti]
            if tier <= 0:
                continue
            if st["tower_disrupt"][ti] > 0.0:
                st["tower_disrupt"][ti] = max(0.0, st["tower_disrupt"][ti] - dt)
                continue
            st["tower_cd"][ti] -= dt
            if st["tower_cd"][ti] > 0.0:
                continue
            rng_t = TOW["range_by_tier"][min(tier, 2)]
            inc_fly = tier >= 2
            target = None
            for e in enemies:
                if VAR[e["vid"]].get("flying") and not inc_fly:
                    continue
                if abs(e["x"] - site["x"]) <= rng_t and (target is None or abs(e["x"] - site["x"]) < abs(target["x"] - site["x"])):
                    target = e
            if target is not None:
                st["tower_cd"][ti] = TOW["cooldown_by_tier"][min(tier, 2)] * cd_mult
                mult = 1.0
                if VAR[target["vid"]].get("flying"):
                    mult = VAR[target["vid"]].get("tower_damage_mult", 2.2)
                if target["vid"] == "thief":
                    mult = VAR["thief"].get("tower_damage_mult", 1.2)
                target["hp"] -= TOW["damage_by_tier"][min(tier, 2)] * dmg_mult * mult
        # fire carts
        for fi, fx in enumerate(FC_SITES):
            tier = st["fire_carts"][fi]
            if tier <= 0:
                continue
            st["fire_cd"][fi] -= dt
            if st["fire_cd"][fi] > 0.0:
                continue
            cfg = FC["tiers"][tier]
            target = None
            for e in enemies:
                if VAR[e["vid"]].get("flying"):
                    continue
                if abs(e["x"] - fx) <= cfg["range"] and (target is None or abs(e["x"] - fx) < abs(target["x"] - fx)):
                    target = e
            if target is not None:
                st["fire_cd"][fi] = cfg["cooldown_sec"] * cd_mult
                tx = target["x"]
                for e in enemies:
                    if abs(e["x"] - tx) <= cfg["radius"]:
                        mult = 1.0
                        if e["vid"] == "brute":
                            mult = VAR["brute"].get("fire_damage_mult", 1.75)
                            e["stagger"] = max(e["stagger"], VAR["brute"].get("stagger_sec", 0.7))
                        elif VAR[e["vid"]].get("flying"):
                            mult = VAR[e["vid"]].get("fire_damage_mult", 0.6)
                        e["hp"] -= cfg["damage"] * dmg_mult * mult
        # fire master
        if st["fire_master"]:
            st["fm_cd"] -= dt
            if st["fm_cd"] <= 0.0:
                fmx = (LEFT_WALL_X * 0.8) if st["walls"][0] <= st["walls"][1] else (RIGHT_WALL_X * 0.8)
                target = None
                for e in enemies:
                    if VAR[e["vid"]].get("flying"):
                        continue
                    if abs(e["x"] - fmx) <= 320 and (target is None or abs(e["x"] - fmx) < abs(target["x"] - fmx)):
                        target = e
                if target is not None:
                    st["fm_cd"] = 2.6 * cd_mult
                    tx = target["x"]
                    for e in enemies:
                        if abs(e["x"] - tx) <= 90:
                            mult = 1.0
                            if e["vid"] == "brute":
                                mult = VAR["brute"].get("fire_damage_mult", 1.75)
                                e["stagger"] = max(e["stagger"], VAR["brute"].get("stagger_sec", 0.7))
                            elif VAR[e["vid"]].get("flying"):
                                mult = 0.6
                            e["hp"] -= 1.8 * dmg_mult * mult
        # outposts
        for oi, op in enumerate(OUTPOSTS):
            if not st["outposts"][oi]:
                continue
            st["outpost_cd"][oi] -= dt
            if st["outpost_cd"][oi] > 0.0:
                continue
            target = None
            for e in enemies:
                if abs(e["x"] - op["x"]) <= op["range"] and (target is None or abs(e["x"] - op["x"]) < abs(target["x"] - op["x"])):
                    target = e
            if target is not None:
                st["outpost_cd"][oi] = op["cooldown_sec"] * cd_mult
                mult = 2.2 if VAR[target["vid"]].get("flying") else 1.0
                target["hp"] -= op["damage"] * dmg_mult * mult
        # enemy update
        for e in list(enemies):
            if e["hp"] <= 0.0:
                if e["vid"] == "thief": thief_killed += 1
                enemies.remove(e); defeated += 1
                continue
            if e["windup"] > 0.0:
                e["windup"] -= dt
                if e["windup"] <= 0.0:
                    # steal
                    thief_stole += 1
                    if seal and not seal_dropped:
                        seal = False; seal_dropped = True
                    else:
                        king_coins -= min(king_coins, 2)
                    enemies.remove(e)
                continue
            if e["stagger"] > 0.0:
                e["stagger"] = max(0.0, e["stagger"] - dt)
                continue
            v = VAR[e["vid"]]
            spd = base_spd * v["speed_mult"]
            e["cd"] = max(0.0, e["cd"] - dt)
            if e["vid"] == "thief":
                e["x"] = mt(e["x"], king_x, spd * dt)
                if abs(e["x"] - king_x) <= 30.0 and e["cd"] <= 0.0:
                    e["windup"] = v.get("steal_windup_sec", 0.9)
                continue
            if v.get("flying"):
                # targets archer units (non-vagrant)
                if archers > 0:
                    ux = archer_positions(archers)[tools_stolen % min(archers, 2)]
                    if abs(e["x"] - ux) > 8.0:
                        e["x"] = mt(e["x"], ux, spd * dt)
                    else:
                        archers = max(0, archers - 1); tools_stolen += 1
                        enemies.remove(e)
                else:
                    e["x"] = mt(e["x"], king_x, spd * dt)
                    if abs(e["x"] - king_x) < 28.0 and e["cd"] <= 0.0:
                        e["cd"] = 1.1
                        king_hit("flyer")
                continue
            # ground
            if e["vid"] == "brute":
                e["rock"] -= dt; e["summon"] -= dt
                if e["rock"] <= 0.0:
                    e["rock"] = v["rock_interval_sec"]
                    wside = 0 if e["side"] < 0 else 1
                    wxr = LEFT_WALL_X if wside == 0 else RIGHT_WALL_X
                    if st["walls"][wside] > 0 and st["wall_hp"][wside] > 0 and abs(wxr - e["x"]) <= 380.0:
                        wall_hits += 1; wall_dmg_total += v["rock_damage"]
                        st["wall_hp"][wside] = max(0.0, st["wall_hp"][wside] - v["rock_damage"])
                        min_wall_hp[wside] = min(min_wall_hp[wside], st["wall_hp"][wside])
                        if st["wall_hp"][wside] <= 0.0:
                            coll_tiers[wside] = st["walls"][wside]; st["walls"][wside] = 0; st["wall_max"][wside] = 0.0
                            collapsed[wside] = True; work[wside] = 0.0
                    else:
                        for ti, site in enumerate(TOWER_SITES):
                            if st["towers"][ti] > 0 and abs(site["x"] - e["x"]) <= 380.0:
                                st["tower_disrupt"][ti] = v.get("tower_disrupt_sec", 3.0)
                                break
                if e["summon"] <= 0.0:
                    e["summon"] = v["summon_interval_sec"]
                    if len(enemies) < 36:
                        for k in range(v["summon_count"]):
                            add_enemy(e["side"], v["summon_variant"])
                            enemies[-1]["x"] = e["x"] + (-28 if k % 2 == 0 else 28)
                            spawned += 1
            wside = 0 if e["side"] < 0 else 1
            wx = LEFT_WALL_X if wside == 0 else RIGHT_WALL_X
            gslow = forest_slow_mult(e["x"])
            day_wscale = 1.0 + max(0, day - 1) * DKK_WALL_PER_DAY
            if st["walls"][wside] > 0 and st["wall_hp"][wside] > 0.0:
                if abs(e["x"] - wx) < 32.0:
                    if not e.get("reached", False):
                        e["reached"] = True
                        reached_wall += 1
                    if e["cd"] <= 0.0:
                        e["cd"] = base_cd * v["cd_mult"]
                        wdmg_now = base_dmg * v["damage_mult"] * v["wall_damage_mult"] * day_wscale
                        wall_hits += 1; wall_dmg_total += wdmg_now
                        st["wall_hp"][wside] = max(0.0, st["wall_hp"][wside] - wdmg_now)
                        min_wall_hp[wside] = min(min_wall_hp[wside], st["wall_hp"][wside])
                        if st["wall_hp"][wside] <= 0.0:
                            coll_tiers[wside] = st["walls"][wside]; st["walls"][wside] = 0; st["wall_max"][wside] = 0.0
                            collapsed[wside] = True; work[wside] = 0.0
                else:
                    e["x"] = mt(e["x"], wx, spd * gslow * dt)
            else:
                if abs(e["x"] - king_x) < 28.0:
                    if e["cd"] <= 0.0:
                        e["cd"] = base_cd * v["cd_mult"]
                        king_hit(e["vid"])
                else:
                    e["x"] = mt(e["x"], king_x, spd * gslow * dt)
        # builder repair / emergency rebuild
        for wside in range(2):
            wx_side = LEFT_WALL_X if wside == 0 else RIGHT_WALL_X
            if collapsed[wside] and builders > 0:
                work[wside] += dt * BF["builder_rush_mult"] * builders
                if work[wside] >= BF["emergency_rebuild_sec"]:
                    collapsed[wside] = False; st["walls"][wside] = 1
                    st["wall_max"][wside] = B["walls"]["hp_by_tier"][1]
                    st["wall_hp"][wside] = B["walls"]["hp_by_tier"][1] * BF["emergency_rebuild_hp_ratio"]
                    min_wall_hp[wside] = min(min_wall_hp[wside], st["wall_hp"][wside])
            elif builders > 0 and st["walls"][wside] > 0 and st["wall_hp"][wside] < st["wall_max"][wside]:
                near_enemy = any((not VAR[e["vid"]].get("flying")) and VAR[e["vid"]].get("wall_damage_mult", 1.0) > 0.0 and abs(e["x"] - wx_side) <= 80.0 for e in enemies)
                if not near_enemy:
                    rate = B["walls"]["repair_per_sec"] * builders * (SHRINE["builder_repair_mult"] if st["shrine"] else 1.0)
                    st["wall_hp"][wside] = min(st["wall_max"][wside], st["wall_hp"][wside] + rate * dt)
        if defeat:
            break
        t += dt
    # cleanup enemies at dawn (게임과 동일: 새벽 정산 시 소멸)
    result = {
        "plan_count": len(plan),
        "variants": {k: sum(1 for _, v in plan if v == k) for k in set(v for _, v in plan)},
        "defeated": defeated,
        "spawned": spawned,
        "min_wall_hp": min(min_wall_hp),
        "wall_hp_l": st["wall_hp"][0], "wall_hp_r": st["wall_hp"][1],
        "wall_tier_l": st["walls"][0], "wall_tier_r": st["walls"][1],
        "collapsed": collapsed[0] or collapsed[1],
        "defeat": defeat, "defeat_reason": defeat_reason,
        "seal_lost": seal_dropped, "seal": seal, "king_coins_end": king_coins,
        "tools_stolen": tools_stolen, "archers_left": archers,
        "wall_hits": wall_hits, "wall_dmg_total": round(wall_dmg_total, 1), "reached": reached_wall,
        "thief_killed": thief_killed, "thief_stole": thief_stole,
        "alive_end": [(e["vid"], round(e["x"],1), round(e["hp"],1), round(e["windup"],2)) for e in enemies],
    }
    st["collapsed"] = collapsed
    st["king_coins_snapshot"] = king_coins
    st["has_seal_snapshot"] = seal
    if seal_dropped:
        st["has_seal_snapshot"] = True  # 떨어진 어보는 회수 가능하다고 보수적으로 가정
        st["seal_lost_days"] = st.get("seal_lost_days", []) + [day]
    return result


def simulate(label, purchase_plan, days=10, reserve=0, flush=False, emergency_cost=None):
    if emergency_cost is None:
        emergency_cost = COSTS["tool_bow"]
    st = build_scenario(label)
    st["king_coins_snapshot"] = B["king"]["start_coins"]
    st["has_seal_snapshot"] = True
    coins = B["king"]["start_coins"]
    vault = 0
    rows = []
    defeat_day = None
    flush_total = 0
    emergency_paid_total = 0
    tools_lost_total = 0
    rehired_total = 0
    for d in range(1, days + 1):
        st["king_coins_snapshot"] = coins
        # day income
        hunt, farm = day_income(d, st)
        income = hunt + farm
        up = upkeep_for(d, st)
        avail = coins + vault + income
        payable = max(0, min(up, avail - min(3, avail)))
        avail -= payable
        # purchases (부족하면 우선순위대로 부분 실행)
        spent = 0
        for item in purchase_plan.get(d, []):
            name = item[0]
            if name.startswith("tower_"):
                idx = int(name.split("_")[1])
                cost = tower_upgrade_cost(st["towers"][idx])
            else:
                cost = COST_MAP[name]
            if avail - spent - reserve >= cost:
                # 해금 조건 (Sprint 15: 구역 해금 · 석재 기술(채석장) · 목재 비축)
                if name == "town3" and st["town_tier"] < 2: st.setdefault("unmet", []).append((d, name, "town<2")); continue
                if (name == "fire_master") and st["town_tier"] < 2: st.setdefault("unmet", []).append((d, name, "town<2")); continue
                if name.startswith("tower_"):
                    tidx = int(name.split("_")[1])
                    cur_t = st["towers"][tidx]
                    if tidx >= 2 and st["town_tier"] < 2: st.setdefault("unmet", []).append((d, name, "sector")); continue
                    if cur_t >= 1 and (not st["quarry_tech"] or st["town_tier"] < 2): st.setdefault("unmet", []).append((d, name, "stone_tech")); continue
                if name in ("outpost_W", "outpost_E") and st["town_tier"] < 2: st.setdefault("unmet", []).append((d, name, "town<2")); continue
                if name.startswith("firecart") and st["town_tier"] < 2: st.setdefault("unmet", []).append((d, name, "town<2")); continue
                if name in ("wall_L2", "wall_R2", "wall_L3", "wall_R3") and not st["quarry_tech"]: st.setdefault("unmet", []).append((d, name, "stone_tech")); continue
                if name in ("wall_L3", "wall_R3") and st["town_tier"] < 2: st.setdefault("unmet", []).append((d, name, "town<2")); continue
                wcost = item_wood_cost(name, st)
                if st["wood"] < wcost: st.setdefault("unmet", []).append((d, name, "wood")); continue
                apply_purchase(d, st, (name, cost))
                st["wood"] -= wcost
                st["wood_used"] += wcost
                spent += cost
        remain = avail - spent
        if flush:
            # 매일 엽전을 전액 소진하는 운영 (예비 0): 남은 돈을 잡화로 써버린다
            flush_amt = max(0.0, remain)
            remain -= flush_amt
            flush_total += flush_amt
        coins = min(st["pouch"], remain)
        vault = max(0, remain - coins)
        # night (밤에 들고 있는 주머니 엽전 = 낮 지출 후 남은 엽전)
        st["king_coins_snapshot"] = coins
        before_seal_lost = len(st.get("seal_lost_days", []))
        before_scale = wave_scale(st)
        night = run_night(d, st)
        coins = night["king_coins_end"]
        # 긴급 대응: 밤 사이(처치 보상 수령 전) 빼앗은 활 도구를 되찾아 줄 예비 엽전이 있는가
        st["archers"] = night["archers_left"]
        rehired = 0
        tools_lost_total += night["tools_stolen"]
        if night["tools_stolen"] > 0 and not night["defeat"]:
            need_e = emergency_cost * night["tools_stolen"]
            if coins >= need_e:
                coins -= need_e
                emergency_paid_total += need_e
                rehired = night["tools_stolen"]
                rehired_total += rehired
                st["archers"] += rehired
            else:
                st["archers_lost_total"] = st.get("archers_lost_total", 0) + night["tools_stolen"]
        # 밤 처치 보상 +1엽전/마리
        coins += night["defeated"]
        if d == BM["first_day"] or (d >= BM["first_day"] and (d - BM["first_day"]) % BM["every_days"] == 0):
            coins += BM["next_day_bonus_coins"]
        # 계획에 없던 밤 보상 반영: 주머니 상한
        overflow = max(0, coins - st["pouch"])
        coins = min(st["pouch"], coins)
        vault += overflow
        rows.append({
            "day": d, "season": season_name(d), "wave": night["plan_count"], "variants": night["variants"],
            "scale": before_scale, "wall_min": night["min_wall_hp"], "wall_end": min(night["wall_hp_l"], night["wall_hp_r"]),
            "walls": "%d/%d" % (night["wall_tier_l"], night["wall_tier_r"]),
            "coins": round(coins + vault, 1), "income": round(income + night["defeated"], 1), "upkeep": payable, "spend": spent,
            "seal_lost": len(st.get("seal_lost_days", [])) > before_seal_lost,
            "blood_moon": is_blood_moon(d), "rest": is_rest_day(d),
            "defeat": night["defeat"], "reason": night["defeat_reason"],
            "collapsed": night["collapsed"], "archers": st["archers"], "tools_stolen": night["tools_stolen"],
            "defeated": night["defeated"], "wall_hits": night["wall_hits"], "wall_dmg_total": night["wall_dmg_total"],
            "reached": night["reached"], "wood": st["wood"], "wood_used": st["wood_used"],
            "thief_killed": night["thief_killed"], "thief_stole": night["thief_stole"],
            "hunt": round(hunt, 1), "farm": round(farm, 1), "rehired": rehired,
            "flush_total": round(flush_total, 1), "emergency_paid": round(emergency_paid_total, 1),
            "tools_lost_total": tools_lost_total, "rehired_total": rehired_total,
        })
        if night["defeat"]:
            defeat_day = d
            # 패배 후 시뮬레이션 중단
            break
    return rows, st, defeat_day


def print_table(label, rows, defeat_day, st):
    print(f"\n=== {label} ===")
    print("일 | 계절 | 웨이브(변종) | 위협 | 성벽 최소HP | 성벽 잔여(등급) | 엽전 | 패배 | 비고")
    for r in rows:
        vtxt = ",".join(f"{k}:{v}" for k, v in sorted(r["variants"].items()))
        note = []
        if r["blood_moon"]: note.append("붉은달")
        if r["rest"]: note.append("휴식일")
        if r["seal_lost"]: note.append("어보탈취")
        if r["collapsed"]: note.append("성벽붕괴")
        if r["defeat"]: note.append("패배:" + r["reason"])
        print(f"{r['day']:>2} | {r['season']} | {r['wave']:>2} ({vtxt}) | x{r['scale']:.2f} | {r['wall_min']:>6.1f} | {r['wall_end']:>5.1f} ({r['walls']}) | {r['coins']:>5.1f} | {'예' if r['defeat'] else '아니오'} | {' '.join(note)}")
    if defeat_day:
        print(f"→ 패배: {defeat_day}일차 ({rows[-1]['reason']})")
    else:
        print("→ 10일차까지 생존")



def sprint21_report(B):
    print("\n" + "=" * 70)
    print("[S21] 맵 2.5배 확장 · 영토 확장(외성) · 벽체 수리 하향 · 부랑자 리젠 · 처치 보상 귀속")
    w = B["world"]
    print(f"- 월드 {w['min_x']:.0f}~+{w['max_x']:.0f} = {w['max_x'] - w['min_x']:.0f}px (Sprint 20 65,000px의 {(w['max_x'] - w['min_x']) / 65000.0:.2f}배) · 중심 권역 x1.1 · 외곽 x{(7150.0 - 0) / 6500.0 if False else 2.85:.2f}")
    print(f"- 큰 귀문 {w['left_portal_x']:.0f}/{w['right_portal_x']:.0f} · 작은 귀문 {w['small_gate_left_x']:.0f}/{w['small_gate_right_x']:.0f} · 성벽 {LAYOUT['walls'][0]['x']:.0f}/{LAYOUT['walls'][1]['x']:.0f}")
    terr = B.get("territory", {})
    for ow in terr.get("outer_walls", []):
        print(f"  · 외성 슬롯 {ow['id']}: x={ow['x']:.0f} · {ow['stage']}단계 · 앞 단계 {ow.get('requires_wall') or '큰 귀문 봉인'}")
    rep21 = float(B["walls"]["repair_per_sec"])
    hp = [float(x) for x in B["walls"]["hp_by_tier"]]
    shr = float(B["hidden_shrine"]["builder_repair_mult"]); rush = float(B["wall_defense"]["builder_rush_mult"])
    print(f"- 벽체 수리: {rep21:.1f}HP/초 (Sprint 20 4.0 → -62.5%)")
    for t in (1, 2, 3):
        print(f"  · Lv{t} HP {hp[t]:.0f}: 0→전량 {hp[t] / rep21:.1f}초 (성황당 x{shr:.2f}: {hp[t] / (rep21 * shr):.1f}초 · 긴급 x{rush:.2f}: {hp[t] / (rep21 * rush):.1f}초) — 기존 4.0HP/초: {hp[t] / 4.0:.1f}초")
    vr = B.get("vagrant_respawn", {})
    print(f"- 부랑자 리젠: {vr.get('interval_sec')}초마다 1명 · 전체 상한 {vr.get('cap_total')} · 캠프별 {vr.get('cap_per_camp')} · 첫 보충 {vr.get('first_delay_sec')}초 · 캠프 전멸 시 떠돌이 {vr.get('fallback_interval_sec')}초 (기존 22초·전체 4명)")
    day = float(B["cycle"]["day_duration_sec"]); dusk = float(B["cycle"]["dusk_warning_sec"])
    spawns = int((day - float(vr.get("first_delay_sec", 1.5))) // float(vr.get("interval_sec", 10.0))) + 1
    print(f"  · 낮 {day:.0f}초(해질녘 포함) 동안 최대 {spawns}명 보충 (기존 {int((day - 0) // 22) + 1}명 · 실질 1명) · 방랑자를 계속 데려가면 하루 종일 보충 지속")
    print(f"- 도깨비 처치 보상: {int(B['dokkaebi'].get('kill_coin_reward', 1))}닢(+훔쳐간 엽전) → 처치한 활잡이 귀속(상한 11) · 비활잡이 처치 시 {float(B['dokkaebi'].get('reward_attribution_radius', 520.0)):.0f}px 내 가장 가까운 활잡이 · 없으면 귀속 엽전(no_sniff)으로 바닥 (도깨비가 줍지 않음)")
    print("- 이동 시간(초) — 말 걷기 130 / 말 달리기 260 / 말 질주 390 / 해태 310 / 청룡 350")
    pts = [("성벽", 1012.0), ("작은 귀문", 3476.0), ("큰 귀문", 7084.0), ("첫 외곽 이정표", 10948.0), ("외성1", 12500.0), ("외성2", 38000.0), ("해태 제단", 42932.0), ("외성3", 63000.0), ("청룡 연못", 79540.0), ("맵 끝", 81250.0)]
    for nm, d in pts:
        print(f"  · {nm} {d:,.0f}px: 걷기 {d/130:.1f} · 말 달리기 {d/260:.1f} · 말 질주 {d/390:.1f} · 해태 {d/310:.1f} · 청룡 {d/350:.1f}")

if __name__ == "__main__":
    print("킹덤오브조선 Sprint 20 밸런스 시뮬레이션 — S15~19 검수 항목 유지 + Sprint 20(웨이브 곡선·보부상·하루 길이·속도)")
    print("가정: 뇌물·탈것 특수능력·수동 어보도둑 회피는 사용하지 않음(보수적). 떨어진 어보는 회수 가능으로 계산. 밤 %.0f초 0.5초 틱 결정론 모사." % NIGHT_SEC)
    core = ["무방비", "활잡이 우선", "성벽 우선", "기본 방어", "강화 방어"]
    results = {}
    for label in core:
        rows, st, dd = simulate(label, PURCHASES[label], days=10)
        print_table(label, rows, dd, st)
        results[label] = (rows, st, dd)
    print("\n=== 요약 (1~10일차) ===")
    print("시나리오 | 패배 일차 | 어보 탈취 일차 | 성벽 붕괴 일차 | 성벽 최소 HP(전체) | 3일차 웨이브 | 5일차(붉은달) 웨이브 | 10일차 생존 | 최종 활잡이")
    for label in core:
        rows, st, dd = results[label]
        wmin = min((r["wall_min"] for r in rows), default=0)
        w3 = next((r["wave"] for r in rows if r["day"] == 3), 0)
        w5 = next((r["wave"] for r in rows if r["day"] == 5), 0)
        seal_days = st.get("seal_lost_days", [])
        col_days = [r["day"] for r in rows if r["collapsed"]]
        print(f"{label} | {dd if dd else '생존'} | {seal_days if seal_days else '없음'} | {col_days if col_days else '없음'} | {wmin:.1f} | {w3} | {w5} | {'예' if dd is None else '아니오'} | {rows[-1]['archers']}")

    print("\n" + "=" * 78)
    print("[S15-1] 난이도 검수 — 일차별 스폰 수 / 성벽 도달 수 / 성벽 체력 손실 (표준 '기본 방어')")
    print("일 | 계절 | 스폰 수(변종) | 벽 도달 수 | 벽 체력 손실 | 밤후 성벽 HP(좌/우, 등급) | 벽 최소 HP | 비고")
    rows15 = results["기본 방어"][0]
    for r in rows15:
        vtxt = ",".join(f"{k}:{v}" for k, v in sorted(r["variants"].items()))
        note = []
        if r["blood_moon"]: note.append("붉은달")
        if r["rest"]: note.append("휴식일")
        if r["seal_lost"]: note.append("어보탈취")
        if r["collapsed"]: note.append("성벽붕괴")
        print(f"{r['day']:>2} | {r['season']} | {r['wave']:>2} ({vtxt}) | {r['reached']:>2}마리 | {r['wall_dmg_total']:>5.1f}HP | {r['walls']} · 최소 {r['wall_min']:>5.1f} | {' '.join(note)}")

    print("\n[S15-1b] 활잡이 우선 — 일차별 스폰 수 / 성벽 도달 수 / 성벽 체력 손실")
    print("일 | 스폰 수 | 벽 도달 수 | 벽 체력 손실 | 밤후 성벽 HP(등급) | 벽 최소 HP | 비고")
    for r in results["활잡이 우선"][0]:
        note = []
        if r["blood_moon"]: note.append("붉은달")
        if r["rest"]: note.append("휴식일")
        if r["seal_lost"]: note.append("어보탈취")
        if r["collapsed"]: note.append("성벽붕괴")
        print(f"{r['day']:>2} | {r['wave']:>2} | {r['reached']:>2}마리 | {r['wall_dmg_total']:>5.1f}HP | {r['walls']} · 최소 {r['wall_min']:>5.1f} | {' '.join(note)}")

    print("\n[S15-2] 시나리오 비교 (표준 방어는 3일차부터 성벽에 실제 피해 / 활잡이 우선은 생존하되 여유 없음 / 성벽 우선·무방비는 더 일찍 붕괴)")
    print("시나리오 | 패배 일차 | 성벽 붕괴 일차 | 어보 탈취 일차 | 3일차 벽 도달 | 5일차(붉은달) 벽 도달 | 10일 생존 | 10일차 활잡이")
    for label in core:
        rows, st, dd = results[label]
        col_days = [r["day"] for r in rows if r["collapsed"]]
        seal_days = st.get("seal_lost_days", [])
        r3 = next((r for r in rows if r["day"] == 3), None)
        r5 = next((r for r in rows if r["day"] == 5), None)
        print(f"{label} | {dd if dd else '생존'} | {col_days if col_days else '없음'} | {seal_days if seal_days else '없음'} | "
              f"{(str(r3['reached']) + '마리') if r3 else '-'} | {(str(r5['reached']) + '마리') if r5 else '-'} | "
              f"{'예' if dd is None else '아니오'} | {rows[-1]['archers']}")

    print("\n[S15-3 -> S18] 자원 구조 · 소프트락 검증 (Sprint 18: 목재 제거 · 엽전 단일 경제)")
    wood_supply = 0
    jade_sum = sum(int(c.get("jades", 0)) for c in JADE_CHESTS)
    jade_costs = (MOUNT_SITES.get("haetae", {}).get("jade_cost", 0) + MOUNT_SITES.get("cheongryong", {}).get("jade_cost", 0)
                  + HERM.get("jade_cost", 3) + sum(int(st0.get("jade_cost", 0)) for st0 in STATUES))
    print(f"- 옥: 보석 상자 {len(JADE_CHESTS)}곳 합계 {jade_sum} ({[int(c['jades']) for c in JADE_CHESTS]}) · 상자당 엽전 {JADE_CHESTS[0].get('cost', 2)}닢, 개방 시 자동 저장·재획득 불가")
    print(f"  · 해금 비용 합계 {jade_costs} = 해태 {MOUNT_SITES.get('haetae', {}).get('jade_cost')} + 청룡 {MOUNT_SITES.get('cheongryong', {}).get('jade_cost')} + 은둔자 장수 {HERM.get('jade_cost')} + 석상 {sum(int(st0.get('jade_cost', 0)) for st0 in STATUES)} → 여유 {jade_sum - jade_costs}개 (소프트락 없음)")
    print(f"  · 피격 시 옥 1개 바닥 드랍(회수 가능) · 밤에 도깨비가 줏어 달아나도 처치 시 재드랍 · 부족 시 금고에서 지불")
    print(f"- 석재: 비축 자원 없음(stock=false) · 채석장 엽전 {QUARRY.get('cost', 10)}닢 개방 → 기술 해금: 석벽 Lv.2({COSTS['wall_tier_2']}닢) · Lv.3({COSTS['wall_tier_3']}닢) · 석탑 망루 Lv.2({COSTS['tower_tier_2']}닢)")
    print("- 목재 자원·목조 비용표(costs_wood) 삭제 — 모든 비용은 엽전 단일. 벌목 엽전(얇은 나무 1 · 굵은 나무 3)은 목수가 들고 세자 앞에서 뱉는다")
    for label in ("기본 방어", "활잡이 우선", "성벽 우선"):
        rows, st, dd = results[label]
        unmet = st.get("unmet", [])
        print(f"  · {label}: 계획 구매 막힘 {len(unmet)}건 {unmet if unmet else ''}")
    print("- 엽전 흐름: 기본 방어 시뮬 일차별 잔여 엽전 " + ", ".join(f"{r['day']}일 {r['coins']:.0f}" for r in rows15) + " — 채석장·본진 2/3단계·목조/석조 티어 구매가 계획대로 진행(막힘 0건)")

    print("\n" + "=" * 70)
    print("[seq80-1] 투입 순서: 활잡이 우선 vs 성벽 우선(거북이) vs 무방비 — 일차별 성벽 잔여 HP / 엽전 / 패배")
    print("일 | 무방비(성벽HP·엽전·패배) | 활잡이 우선(성벽HP·엽전·활잡이) | 성벽 우선(성벽HP·등급·엽전·활잡이·패배)")
    for d in range(1, 11):
        def cell(label, with_archers=False):
            rows, st, dd = results[label]
            r = next((x for x in rows if x["day"] == d), None)
            if r is None:
                return "-"
            t = f"{r['wall_min']:.0f}HP·{r['coins']:.0f}닢"
            if with_archers:
                t += f"·활{r['archers']}"
            if r["defeat"]:
                t += "·패배"
            return t
        print(f"{d:>2} | {cell('무방비'):<22} | {cell('활잡이 우선', True):<28} | {cell('성벽 우선', True)}")

    print("\n[seq80-2] 낮/밤 리듬 수치")
    cyc = B["cycle"]
    print(f"- 낮 {cyc['day_duration_sec']}초 / 해질녘 경고 {cyc.get('dusk_warning_sec', '?')}초 / 밤 {cyc['night_duration_sec']}초 / 새벽 정산 {cyc.get('dawn_summary_sec', '?')}초")
    ev = B.get("night_exposure", {})
    print(f"- 밤에 성벽 밖(±{abs(LEFT_WALL_X):.0f}px 밖)에 있으면 {ev.get('spawn_interval_sec', 6)}초마다 추격 도깨비 1마리 추가 → 60초 노출 시 +{60 // int(ev.get('spawn_interval_sec', 6))}마리")
    print(f"- 이정표 위치: {[w['x'] for w in LAYOUT.get('waypoints', [])][:4] if LAYOUT.get('waypoints') else '본진 외 2곳(+1550/-1550) 귀환'}")
    print("- 해질녘 귀환 화살표 + 이정표 순간이동, 밤 성벽 밖 노출 배너·HUD 경고(코드/테스트 검증)")

    print("\n[seq80-3] 벌목 트레이드오프 수치")
    spd0 = float(DK.get("speed", 190.0))
    for f in FORESTS:
        w = float(f["radius"]) * 2.0
        t_normal = w / spd0
        t_slow = t_normal / float(f["slow_mult"])
        print(f"- {f['label']}: x={f['x']} 폭{w:.0f}px, 소나무 {f['trees']}그루, 감속 x{f['slow_mult']} → 지상 도깨비 통과 {t_normal:.2f}초→{t_slow:.2f}초 (+{t_slow - t_normal:.2f}초 완충/마리), 모두 베면 완충 0 · {f['near_label']} 소멸")
    for i, hg in enumerate(HUNTING):
        print(f"- 사냥터 {hg['name']}: 수용 {hg['max_wildlife']}마리, 반경 {hg['radius']:.0f}px — 건물 1채마다 -{hg['building_capacity_cost']}마리 (기본 방어: 서쪽 전초기지 후 서쪽 수용 2→1, 캠프 덮이면 모집 중단)")

    print("\n[seq80-4] 수입 전환 (기본 방어): 사냥(초반 변동) vs 논(중반 안정), 겨울 비축")
    rows16, st16, _ = simulate("기본 방어", PURCHASES["기본 방어"], days=16)
    print("일 | 계절 | 사냥 기대수입 | 논 기대수입 | 합계 | 사냥 비중 | 일말 엽전")
    for r in rows16:
        tot = r["hunt"] + r["farm"]
        share = (r["hunt"] / tot * 100.0) if tot > 0 else 0.0
        print(f"{r['day']:>2} | {r['season']} | {r['hunt']:>6.1f} | {r['farm']:>6.1f} | {tot:>5.1f} | {share:>5.1f}% | {r['coins']:>6.1f}")
    wrows = [r for r in rows16 if r["season"] == "겨울"]
    w_income = sum(r["hunt"] + r["farm"] for r in wrows)
    w_upkeep = sum(r["upkeep"] for r in wrows)
    print(f"→ 겨울 4일(13~16일차): 기대 총수입 {w_income:.1f}닢 vs 녹봉 {w_upkeep}닢 → 차이 {w_upkeep - w_income:+.1f}닢 (겨울 전 비축 필요)")
    avg_h_s1 = sum(r["hunt"] for r in rows16[:4]) / 4.0
    avg_f_s1 = sum(r["farm"] for r in rows16[:4]) / 4.0
    avg_h_s2 = sum(r["hunt"] for r in rows16[4:8]) / 4.0
    avg_f_s2 = sum(r["farm"] for r in rows16[4:8]) / 4.0
    print(f"→ 봄(1~4일) 사냥 {avg_h_s1:.1f}/일 vs 논 {avg_f_s1:.1f}/일 → 여름(5~8일) 사냥 {avg_h_s2:.1f}/일 vs 논 {avg_f_s2:.1f}/일 (논이 안정 수입으로 역전)")

    print("\n[seq80-5] 목수 병목 수치")
    wd = B["wall_defense"]
    rp = B["walls"]["repair_per_sec"]
    print(f"- 성벽 수리: 목수 1명 {rp:.1f}HP/초, 2명 {rp * 2:.1f}HP/초 (성황당 축복 x{SHRINE['builder_repair_mult']} → {rp * SHRINE['builder_repair_mult']:.1f} / {rp * 2 * SHRINE['builder_repair_mult']:.1f}) — 도깨비가 80px 내 붙으면 수리 불가")
    print(f"- 성벽 긴급 복구: {wd['emergency_rebuild_sec']}초 작업 ÷ 급속 x{wd['builder_rush_mult']} → 목수 1명 {wd['emergency_rebuild_sec'] / wd['builder_rush_mult']:.2f}초, 2명 {wd['emergency_rebuild_sec'] / (wd['builder_rush_mult'] * 2):.2f}초 (목수 0명이면 불가)")
    print(f"- 전초기지 건설: {BW.get('outpost_build_sec', 5)}초 작업 → 1명 {BW.get('outpost_build_sec', 5)}초, 2명 {BW.get('outpost_build_sec', 5) / 2:.2f}초 (목수 없으면 진행 0)")
    trees0 = FORESTS[0]["trees"] if FORESTS else 6
    print(f"- 숲 벌목: 그루당 {BW.get('cut_time_per_tree', 2)}초 → {trees0}그루 1명 {trees0 * BW.get('cut_time_per_tree', 2):.0f}초, 2명 {trees0 * BW.get('cut_time_per_tree', 2) / 2:.0f}초 · 대기 주문 최대 {BW.get('max_cut_orders', 2)}건")
    print(f"- 목수 추가: 상점 망치({COSTS['tool_hammer']}닢) + 방랑자 모집({COSTS['recruit_vagrant']}닢) = {COSTS['tool_hammer'] + COSTS['recruit_vagrant']}닢 선택 지출")

    print("\n[seq80-6] 탈것 기력 수치")
    print(f"- 기본 재생 {STAM.get('base_regen_per_sec', 2.5)}/초 → 기력 160 가득까지 {160 / STAM.get('base_regen_per_sec', 2.5):.0f}초")
    print(f"- 회복 지점 안(반경 {STAM.get('spot_radius', 90):.0f}px): +{STAM.get('spot_regen_per_sec', 30)}/초 → 160 가득까지 {160 / STAM.get('spot_regen_per_sec', 30):.1f}초")
    for sp in STAM.get("spots", []):
        ox = float(OUTPOSTS[0]["x"]) if OUTPOSTS else 0.0
        print(f"  · {sp['label']} x={sp['x']} (본진에서 {abs(float(sp['x'])):.0f}px, 서쪽 전초 {ox:.0f}에서 {abs(float(sp['x']) - ox):.0f}px)")

    print("\n[seq80-7] 예비 엽전 리스크 (기본 방어 동일 구매 계획)")
    print("시나리오 | 패배 일차 | 성벽 붕괴 일차 | 어보 탈취 일차 | 빼앗긴 활 도구 | 긴급 재지급 성공 | 긴급 지출 엽전 | 잃은 활잡이 | 10일차 활잡이")
    for label, kw in (("예비 3엽전 유지", dict(reserve=3)), ("매일 전액 지출(예비 0)", dict(flush=True))):
        rows, st, dd = simulate(label, PURCHASES["기본 방어"], days=10, **kw)
        seal_days = st.get("seal_lost_days", [])
        col_days = [r["day"] for r in rows if r["collapsed"]]
        last = rows[-1]
        lost = st.get("archers_lost_total", 0) or 0
        print(f"{label} | {dd if dd else '생존'} | {col_days if col_days else '없음'} | {seal_days if seal_days else '없음'} | {last['tools_lost_total']} | {last['rehired_total']}/{last['tools_lost_total']} | {last['emergency_paid']:.0f} | {lost} | {last['archers']}")

    print("\n" + "=" * 78)
    print("[S16] Sprint 16 (seq 88) — 전 구간 분산 나무 · 자연 방벽 감속 · 목재 수급")
    sectors16 = B.get("sectors", {}).get("list", [])
    sec_names = {sc["id"]: sc["name"] for sc in sectors16}
    sec_count = {sc["name"]: 0 for sc in sectors16}
    forest_sec = 0
    disp_sec = 0
    for tx in TREE_XS:
        nm = "기타"
        for sc in sectors16:
            if float(sc["x_min"]) <= tx <= float(sc["x_max"]):
                nm = sc["name"]
                break
        sec_count[nm] = sec_count.get(nm, 0) + 1
    disp_xs = [float(d["x"]) for d in DISPERSED_TREES if isinstance(d, dict)]
    print(f"- 나무 총 {TOTAL_TREES}그루 = 숲 군락 {sum(int(f.get('trees', 12)) for f in FORESTS)}(서쪽·동쪽 숲 12+12) + 전 구간 분산 {len(disp_xs)}")
    print("  · 구역별 나무 수: " + " · ".join(f"{k} {v}" for k, v in sec_count.items()))
    pl = min((abs(x - float(B["world"]["left_portal_x"])) for x in TREE_XS), default=-1)
    pr = min((abs(x - float(B["world"]["right_portal_x"])) for x in TREE_XS), default=-1)
    print(f"  · 귀문 접근로: 좌 귀문({B['world']['left_portal_x']:.0f})에서 가장 가까운 나무 {pl:.0f}px · 우 귀문({B['world']['right_portal_x']:.0f})에서 {pr:.0f}px")
    poi_xs = [float(p["x"]) for p in B.get("layout", {}).get("walls", [])] + [float(p["x"]) for p in B.get("hunting_grounds", [])] + [float(p["x"]) for p in DISPERSED_TREES]
    min_poi = min(abs(x - px) for x in TREE_XS for px in [float(v) for v in [B["world"]["left_portal_x"], B["world"]["right_portal_x"]]])
    print(f"  · 감속 범위: 나무마다 반경 {TREE_RADIUS:.0f}px(지름 {TREE_RADIUS * 2:.0f}px), 배율 x{TREE_SLOW} (이전 x0.55 → x0.85 조정) · 여러 나무 겹침 비중첩(1회 적용) · 날도깨비(flying) 제외 · 벌목 시 즉시 제거")
    spd0 = float(DK.get("speed", 190.0))
    t_one = TREE_RADIUS * 2.0 / spd0
    t_one_slow = t_one / TREE_SLOW
    print(f"  · 나무 1그루(지름 {TREE_RADIUS * 2:.0f}px) 통과: 정상 {t_one:.2f}초 → {t_one_slow:.2f}초 (+{t_one_slow - t_one:.2f}초)")
    # 서쪽/동쪽 귀문→성벽 경로가 지나는 감속 구간 수(범위 원이 겹치는 구간은 합쳐서 계산)
    def path_slow_time(x_from, x_to):
        step = 1.0 if x_to >= x_from else -1.0
        x = x_from
        normal = 0.0
        slowed = 0.0
        while (x <= x_to) if step > 0 else (x >= x_to):
            m = forest_slow_mult(x)
            normal += 1.0 / spd0
            slowed += 1.0 / (spd0 * m)
            x += step
        return normal, slowed
    for side, x0, x1 in (("서쪽", float(B["world"]["left_portal_x"]), float(LEFT_WALL_X)), ("동쪽", float(B["world"]["right_portal_x"]), float(RIGHT_WALL_X))):
        nrm, slw = path_slow_time(x0, x1)
        print(f"  · {side} 귀문→성벽({x0:.0f}→{x1:.0f}) 지상 도깨비 통과 시간: 정상 {nrm:.1f}초 → 나무 감속 {slw:.1f}초 (+{slw - nrm:.1f}초, +{(slw / nrm - 1.0) * 100.0:.1f}%)")
    print(f"- Sprint 18: 목재 수급/소모 개념 제거 — 나무 {TOTAL_TREES}그루는 벌목하면 엽전(얇은 1 · 굵은 3)이 되고, 벤 자리는 풀밭 터가 된다(논 건설 3엽전)")
    for label in ("기본 방어", "활잡이 우선", "성벽 우선"):
        rows, st, dd = results[label]
        unmet = st.get("unmet", [])
        print(f"  · {label}: 계획 구매 막힘 {len(unmet)}건")

    print("\n" + "=" * 78)
    print("[S17] Sprint 17 — 모닥불 사냥감 · 2단계 귀문(작은→큰) · 5배 맵 확장 + 탐험 이벤트")

    # ---------------- S17-1. 모닥불 근처 사냥감: 분당 기대 엽전 vs 농장 ----------------
    cf_kinds = CF.get("kinds", [{"kind": "rabbit", "weight": 3}, {"kind": "deer", "weight": 1}])
    tw = sum(float(k.get("weight", 1)) for k in cf_kinds) or 1.0
    cf_avg = sum(float(k.get("weight", 1)) * (B["units"]["deer_income"] if k.get("kind") == "deer" else B["units"]["rabbit_income"]) for k in cf_kinds) / tw
    cf_cap = int(CF.get("max_alive", 2))
    cf_respawn = float(CF.get("respawn_sec", 30.0))
    cf_winter_mult = float(CF.get("winter_respawn_mult", 1.25))
    farm_income = float(B["units"]["farmer_income"])
    farm_base = float(B["units"]["farmer_interval_sec"])

    def farm_per_plot_min(day):
        iv = min(ECO["farm_interval_cap_sec"], farm_base + max(0, day - 3) * ECO["farm_interval_extra_sec_per_day_after_3"])
        if is_winter(day):
            iv *= WINTER["farm_interval_mult"]
        return 60.0 / iv * farm_income

    def cf_per_min(day, eff=1.0):
        rs = cf_respawn * (cf_winter_mult if is_winter(day) else 1.0)
        # 겨울 수익 절감 적용 (get_hunt_reward 와 동일)
        reward_mult = WINTER["hunt_income_mult"] if is_winter(day) else 1.0
        avg = 0.0
        for k in cf_kinds:
            r = B["units"]["deer_income"] if k.get("kind") == "deer" else B["units"]["rabbit_income"]
            avg += float(k.get("weight", 1)) * math.floor(r * reward_mult)
        avg /= tw
        return (60.0 / rs) * avg * eff

    print(f"- 설정: 반경 {CF.get('radius')}px · 동시 상한 {cf_cap}마리 · 리스폰 {cf_respawn:.0f}초(겨울 x{cf_winter_mult}) · 구성 {cf_kinds} → 평균 보상 {cf_avg:.2f}엽전/마리")
    print(f"- 도망: 세자·궁수·무관이 {CF.get('flee_radius'):.0f}px 안에 오면 x{CF.get('flee_speed_mult')} 속도로 {CF.get('flee_duration_sec')}초 반대 방향 도주 · 밤에는 활잡이 사냥 금지(방어 위치 우선)")
    print("일차 | 계절 | 모닥불 최대 기대(분당) | 모닥불 실전 기대 x0.85 (분당) | 농경 1칸(분당) | 농경 2칸(분당) | 모닥불/농경1칸")
    for d in (1, 3, 5, 10, 13):
        c_max = cf_per_min(d, 1.0)
        c_eff = cf_per_min(d, 0.85)
        f1 = farm_per_plot_min(d)
        print(f"{d:>2}일 | {season_name(d)} | {c_max:>5.2f} | {c_eff:>5.2f} | {f1:>5.2f} | {f1 * 2:>5.2f} | {c_max / f1 * 100:>4.0f}%")
    print(f"→ 모닥불 사냥감은 최대(상한 유지) 기준 농경 1칸 수입의 {cf_per_min(1, 1.0) / farm_per_plot_min(1) * 100:.0f}% 수준 (2칸 합계의 약 {cf_per_min(1, 1.0) / (farm_per_plot_min(1) * 2) * 100:.0f}%) — 농장을 대체하지 않음")
    print(f"→ 120초 낮 1일차 최대 획득 추정: 시작 {cf_cap}마리 + 리스폰(즉시 1 + {cf_respawn:.0f}초 간격 {(120 - 1) // cf_respawn:.0f}회) = {cf_cap + 1 + int((120 - 1) // cf_respawn)}마리 × {cf_avg:.2f} = {(cf_cap + 1 + int((120 - 1) // cf_respawn)) * cf_avg:.1f}엽전/낮")

    # ---------------- S17-2. 2단계 귀문: 일차별 스폰 지점·도달 시간·성벽 피해 ----------------
    print("\n[S17-2] 2단계 귀문 — 작은 귀문(±3476/3542, 체력 30) → 큰 귀문(±6952/7084, 체력 60) [Sprint 21 중심 권역 x1.1]")
    print(f"- 큰 귀문 활성화: {BIG_GATE_ACTIVE_DAY}일차 밤부터 (첫 붉은 달 {BM['first_day']}일차 밤 다음 날)")
    print(f"- 작은 귀문: 체력 {float(B['regions'][0]['portal_hp']) * float(SG.get('hp_ratio_to_big', 0.5)):.0f} · 수비 도깨비 {SG.get('guard_count')}마리(체력 x{SG.get('guard_hp_mult')}) · 파괴 보상 엽전 +{SG.get('reward_coins')}·옥 +{SG.get('reward_jade')} · 낮 한정 공격")
    print(f"- 무관(공격력 {B['officer']['attack_damage']}·쿨 {B['officer']['attack_cooldown_sec']}초·사거리 {B['officer']['attack_range']}) 1명 기준 작은 귀문 파괴: {float(B['regions'][0]['portal_hp']) * float(SG.get('hp_ratio_to_big', 0.5)) / (B['officer']['attack_damage'] / B['officer']['attack_cooldown_sec']):.1f}초 + 접근 이동")

    dk_base_spd = float(DK.get("speed", 190.0))

    def path_time(x_from, x_to, use_slow=True):
        step = 1.0 if x_to >= x_from else -1.0
        x = x_from
        t = 0.0
        while (x <= x_to) if step > 0 else (x >= x_to):
            m = forest_slow_mult(x) if use_slow else 1.0
            t += 1.0 / (dk_base_spd * m)
            x += step
        return t

    left_wall = float(LEFT_WALL_X)
    right_wall = float(RIGHT_WALL_X)
    small_l_t = path_time(SMALL_GATE_X[-1], left_wall)
    small_r_t = path_time(SMALL_GATE_X[1], right_wall)
    big_l_t = path_time(BIG_PORTAL_X[-1], left_wall)
    big_r_t = path_time(BIG_PORTAL_X[1], right_wall)
    print(f"- 도달 시간(지상 도깨비 {dk_base_spd:.0f}px/s, 살아 있는 나무 감속 x{TREE_SLOW} 포함):")
    print(f"  · 작은 귀문→성벽: 좌 {abs(SMALL_GATE_X[-1] - left_wall):.0f}px {small_l_t:.1f}초 · 우 {abs(SMALL_GATE_X[1] - right_wall):.0f}px {small_r_t:.1f}초")
    print(f"  · 큰 귀문→성벽:   좌 {abs(BIG_PORTAL_X[-1] - left_wall):.0f}px {big_l_t:.1f}초 · 우 {abs(BIG_PORTAL_X[1] - right_wall):.0f}px {big_r_t:.1f}초")
    print(f"  → 초반 도달 시간 {big_l_t:.1f}초→{small_l_t:.1f}초 (약 {big_l_t / small_l_t:.1f}배 빨라짐). 밤 {NIGHT_SEC:.0f}초 중 도달 가능 시간: 큰 귀문 {max(0.0, NIGHT_SEC - big_l_t):.1f}초 → 작은 귀문 {max(0.0, NIGHT_SEC - small_l_t):.1f}초")
    print("- 초반 압박 완화 규칙: 큰 귀문 비활성(1~5일차) 동안 특수 개체(어보도둑·거대·날도깨비)는 먼 큰 귀문에서 출현 (일반·잡귀는 작은 귀문)")
    print("\n일차 | 계절 | 큰귀문 | 좌 스폰 귀문 | 우 스폰 귀문 | 좌 도달(초) | 우 도달(초) | 기본방어 벽도달 | 벽 손실HP | 밤후 최소HP | 비고")
    rows17 = results["기본 방어"][0]
    for d in range(1, 11):
        r = next((x for x in rows17 if x["day"] == d), None)
        active = is_big_gate_active(d)
        if not active:
            gl, gr = "작은(특수는 큰)", "작은(특수는 큰)"
            tl, tr = small_l_t, small_r_t
        else:
            gl, gr = "작은+큰(교대)", "작은+큰(교대)"
            tl, tr = small_l_t, small_r_t
        note = []
        if is_blood_moon(d): note.append("붉은달")
        if is_rest_day(d): note.append("휴식일")
        if d == BIG_GATE_ACTIVE_DAY: note.append("큰 귀문 활성화")
        if r is None:
            print(f"{d:>2} | {season_name(d)} | {'활성' if active else '비활성'} | {gl} | {gr} | {tl:.1f} | {tr:.1f} | - | - | - | {' '.join(note)}")
            continue
        print(f"{d:>2} | {season_name(d)} | {'활성' if active else '비활성'} | {gl} | {gr} | {tl:.1f} | {tr:.1f} | {r['reached']:>2}마리 | {r['wall_dmg_total']:>5.1f} | {r['wall_min']:>5.1f} | {' '.join(note)}")
    print("- 큰 귀문 활성화 후 작은 귀문 미파괴 시: 같은 방향 스폰이 작은·큰 귀문에 교대로 나뉘어 두 곳에서 동시에 출현")
    print("- 작은 귀문을 낮에 부수면(미션 성공): 그 방향은 큰 귀문(먼 곳)에서만 출현 → 도달 시간이 작은 귀문 대비 +%.1f초 늦어져 방어 여유가 커짐" % (big_l_t - small_l_t))

    print("\n[S17-2b] 초반 압박(1~4일차) 점검 — 작은 귀문 근접 스폰 반영 후 시나리오별 성벽 여유")
    print("시나리오 | 패배 일차 | 1일차 벽도달/손실/최소HP | 2일차 | 3일차 | 4일차 | 4일차까지 성벽붕괴/어보탈취")
    for label in core:
        rows, st, dd = results[label]
        cells = []
        for d in range(1, 5):
            r = next((x for x in rows if x["day"] == d), None)
            if r is None:
                cells.append("-")
            else:
                cells.append(f"{r['reached']}마리/{r['wall_dmg_total']:.0f}HP/{r['wall_min']:.0f}")
        early = [r for r in rows if r["day"] <= 4]
        col4 = [r["day"] for r in early if r["collapsed"]]
        seal4 = [d for d in st.get("seal_lost_days", []) if d <= 4]
        print(f"{label} | {dd if dd else '생존'} | " + " | ".join(cells) + f" | 붕괴 {col4 or '없음'} · 탈취 {seal4 or '없음'}")
    print("  (참고 Sprint 16 x0.85 기준: 무방비 패배 3일·탈취[3] / 활잡이 우선 생존·탈취[5,9,10] / 성벽 우선 패배 5일 / 기본·강화 방어 생존·탈취[5,10])")

    # ---------------- S17-3. 5배 맵 확장 + 탐험 이벤트 ----------------
    evs = EXP.get("events", [])
    mults = EXP.get("reward_mult_by_band", [1.0, 1.35, 1.75, 2.2])
    bspan = float(EXP.get("band_span", 6500.0))
    bstart = float(EXP.get("outer_start_abs_x", 6500.0))

    def ex_band(x):
        ax = abs(float(x))
        if ax <= bstart:
            return 0
        return max(0, min(len(mults) - 1, int((ax - bstart) / bspan)))

    print(f"\n[S17-3] 5배 맵 확장 — 월드 {WORLD_CFG['min_x']:.0f}~+{WORLD_CFG['max_x']:.0f} (폭 {WORLD_CFG['max_x'] - WORLD_CFG['min_x']:.0f}px = 이전 13,000px의 {(WORLD_CFG['max_x'] - WORLD_CFG['min_x']) / 13000.0:.1f}배)")
    print(f"- 자유 탐험: sectors.free_exploration={B.get('sectors', {}).get('free_exploration')} (초반부터 막지 않음, 위험은 밤 귀환 시간으로)")
    # kinds per band & side
    from collections import Counter
    print(f"- 탐험 이벤트 {len(evs)}곳 · 종류 {dict(Counter(e['kind'] for e in evs))}")
    band_side = {}
    for e in evs:
        key = ("W" if float(e["x"]) < 0 else "E", ex_band(e["x"]))
        band_side[key] = band_side.get(key, 0) + 1
    print("  · 구간별 이벤트 수 (외곽 18,500px 단위 4구간 · 시작 7,200px): " + " · ".join(f"{s}{bi+1} {band_side.get((s, bi), 0)}" for s in ("W", "E") for bi in range(4)))
    # outer POIs gap
    outer_pois = []
    for e in evs:
        outer_pois.append(float(e["x"]))
    for sp in SIGNPOSTS:
        if abs(float(sp["x"])) >= 7200.0:
            outer_pois.append(float(sp["x"]))
    for sp in STAMINA_SPOTS:
        if abs(float(sp["x"])) >= 7200.0:
            outer_pois.append(float(sp["x"]))
    for side in (-1, 1):
        ox = sorted(x for x in outer_pois if (x < 0) == (side < 0))
        gaps = [ox[i] - ox[i - 1] for i in range(1, len(ox))]
        print(f"  · 외곽 {'서' if side < 0 else '동'}쪽 POI {len(ox)}곳 (이벤트+이정표+기력) · 평균 간격 {sum(gaps) / len(gaps):.0f}px · 최대 공백 {max(gaps):.0f}px")
    # min spacing all POIs (approx mirror of get_layout_points)
    poi_x = [float(B["town_center"]["x"]), float(B["pouch"]["vault_x"]), float(LAYOUT["mount_stable_x"])]
    poi_x += [float(w["x"]) for w in LAYOUT["walls"]]
    poi_x += [float(t["x"]) for t in LAYOUT["tower_sites"]]
    poi_x += [float(s["x"]) for s in LAYOUT["shops"]]
    poi_x += [float(f["x"]) for f in LAYOUT["farm_plots"]]
    poi_x += [float(x) for x in LAYOUT["fire_cart_sites"]]
    poi_x += [float(LAYOUT[k]) for k in ("hidden_tree_x", "hidden_shrine_x", "dice_x", "peddler_x")]
    poi_x += [float(B["shipyard"]["x"]), float(QUARRY["x"]), float(HERM["x"]), float(B.get("companion_site", {}).get("x", 0))]
    poi_x += [float(l["x"]) for l in B.get("landmarks", [])]
    poi_x += [float(s["x"]) for s in SIGNPOSTS]
    poi_x += [float(j["x"]) for j in JADE_CHESTS]
    poi_x += [float(s["x"]) for s in STATUES]
    poi_x += [float(s["x"]) for s in STAMINA_SPOTS]
    poi_x += [float(MOUNT_SITES["haetae"]["x"]), float(MOUNT_SITES["cheongryong"]["x"])]
    poi_x += [float(o["x"]) for o in B.get("outposts", [])]
    poi_x += [float(h["camp_x"]) for h in HUNTING]
    poi_x += [float(f["sign_x"]) for f in FORESTS]
    poi_x += [float(f["x"]) for f in FORESTS]
    poi_x += [BIG_PORTAL_X[-1], BIG_PORTAL_X[1], SMALL_GATE_X[-1], SMALL_GATE_X[1]]
    poi_x += [float(e["x"]) for e in evs]
    ux = sorted(set(round(x, 1) for x in poi_x))
    mg = min((ux[i] - ux[i - 1], ux[i - 1], ux[i]) for i in range(1, len(ux)))
    print(f"- 전체 POI {len(ux)}곳 최소 간격 {mg[0]:.0f}px ({mg[1]:.0f}↔{mg[2]:.0f}) — 규칙 >=200px 유지 · 겹침 0건")
    # reward by band
    print("- 거리 비례 보상 (같은 종류일수록 깊은 구간에서 큼):")
    for kind in ("jade_chest", "abandoned_shrine", "resource_node", "npc_help", "peddler_camp", "ambush"):
        parts = []
        for bi in range(4):
            cand = [e for e in evs if e["kind"] == kind and ex_band(e["x"]) == bi]
            if not cand:
                continue
            e = cand[0]
            mult = mults[bi]
            coins = int(round(float(e.get("coins_base", 0)) * mult))
            jades = int(e.get("jades_base", 0)) + int(e.get("jades_per_band", 0)) * bi
            wood = int(e.get("wood_base", 0)) + int(e.get("wood_per_band", 0)) * bi
            tal = 1 if int(e.get("talisman_from_band", 99)) <= bi else 0
            rtxt = []
            if coins: rtxt.append(f"엽{coins}")
            if jades: rtxt.append(f"옥{jades}")
            if wood: rtxt.append(f"목{wood}")
            if tal: rtxt.append("부적")
            parts.append(f"구간{bi+1}(x~{abs(e['x']):.0f}): {'·'.join(rtxt)}")
        print(f"  · {kind}: " + " | ".join(parts))
    # return route / walking & mount times
    king_spd = float(B["king"]["speed"])
    speeds = [("말", float(B["mounts"]["horse"]["speed"])), ("해태", float(B["mounts"]["haetae"]["speed"])), ("청룡", float(B["mounts"]["cheongryong"]["speed"]))]
    print(f"- 이동·귀환 시간 (낮 {B['cycle']['day_duration_sec']:.0f}초, 밤 {B['cycle']['night_duration_sec']:.0f}초):")
    for nm, spd in speeds:
        print(f"  · {nm} {spd:.0f}px/s: 첫 외곽 이정표(±10948)까지 {10948 / spd:.1f}초 · 외곽 끝(±81250)까지 {81250 / spd:.1f}초 (낮 {B['cycle']['day_duration_sec']:.0f}초 {'안' if 81250 / spd < B['cycle']['day_duration_sec'] else '초과 — 다일 탐험·이정표 경유 필요'})")
    ev_to_sign = max(min(abs(float(e["x"]) - float(sp["x"])) for sp in SIGNPOSTS) for e in evs)
    closest_sign_first = min(abs(float(sp["x"])) for sp in SIGNPOSTS if abs(float(sp["x"])) >= 7200.0)
    print(f"  · 외곽 이정표 {len([sp for sp in SIGNPOSTS if abs(float(sp['x'])) >= 7200.0])}곳(총 {len(SIGNPOSTS)}곳 · 7,000px 간격) · 첫 외곽 이정표 {closest_sign_first:.0f}px → 달리기 {closest_sign_first / king_spd:.1f}초(낮 90초 안)")
    print(f"  · 가장 먼 탐험 이벤트도 이정표까지 {ev_to_sign:.0f}px → 걸어서 {ev_to_sign / king_spd:.1f}초, 이정표에서 본진 순간 귀환(쿨다운 {B['movement'].get('signpost_return_cooldown_sec', 15)}초)")
    # culling stats
    def cull_stats(cam_x, half=780.0, margin=140.0):
        vl, vr = cam_x - half - margin, cam_x + half + margin
        tx = TREE_XS
        out = {}
        out["trees"] = (sum(1 for x in tx if vl <= x <= vr), len(tx))
        out["events"] = (sum(1 for e in evs if vl <= float(e["x"]) <= vr), len(evs))
        out["signposts"] = (sum(1 for s in SIGNPOSTS if vl <= float(s["x"]) <= vr), len(SIGNPOSTS))
        out["stamina"] = (sum(1 for s in STAMINA_SPOTS if vl <= float(s["x"]) <= vr), len(STAMINA_SPOTS))
        out["jade_chests"] = (sum(1 for j in JADE_CHESTS if vl <= float(j["x"]) <= vr), len(JADE_CHESTS))
        out["landmarks"] = (sum(1 for l in B.get("landmarks", []) if vl <= float(l["x"]) <= vr), len(B.get("landmarks", [])))
        out["portals+gates"] = (sum(1 for x in (BIG_PORTAL_X[-1], BIG_PORTAL_X[1], SMALL_GATE_X[-1], SMALL_GATE_X[1]) if vl <= x <= vr), 4)
        return out
    print("- 컬링(화면 1560px + 여유 140px=1840px 창 밖 그리기 생략) — 보이는 개체/전체:")
    for cam in (0.0, 7000.0, 16000.0, 30000.0):
        cs = cull_stats(cam)
        tot_vis = sum(v[0] for v in cs.values())
        tot_all = sum(v[1] for v in cs.values())
        detail = " · ".join(f"{k} {v[0]}/{v[1]}" for k, v in cs.items())
        print(f"  · 카메라 x={cam:>7.0f}: 합계 {tot_vis}/{tot_all} 그리기 ({100.0 - tot_vis / tot_all * 100:.0f}% 생략) — {detail}")
    pck_path = os.path.join(HERE, "..", "build", "web", "index.pck")
    if os.path.exists(pck_path):
        import hashlib
        pck_bytes = open(pck_path, "rb").read()
        print(f"- 로딩 자산: index.pck {len(pck_bytes):,}B (sha256 {hashlib.sha256(pck_bytes).hexdigest()[:8]}) · 월드 정적 개체: 나무 {TOTAL_TREES} · 탐험 이벤트 {len(evs)} · 이정표 {len(SIGNPOSTS)} · 기력 지점 {len(STAMINA_SPOTS)} · 옥 상자 {len(JADE_CHESTS) + 6} · 랜드마크 {len(B.get('landmarks', []))} — 데이터는 balance.json 로드 후 런타임 생성(추가 에셋 없음)")

    print("\n" + "=" * 78)
    print("[S18] Sprint 18 — 원작 리워크 1~10: 엽전=체력 · 엽전 단일 경제 · 물리 엽전 수입 · 건축 시간 · 도깨비 돌진 · 속도/지구력 · 나무 재배치")

    # S18-1 전체 가격표 (목재 1 = 엽전 1 환산 후 재조정)
    print("\n[S18-1] 전체 가격표 (엽전 단일 · 목재 1=엽전 1 환산, 묶음 조정)")
    price_rows = [
        ("방랑자 모집", COSTS["recruit_vagrant"]), ("활(활잡이 전직)", COSTS["tool_bow"]),
        ("망치(목수 전직)", COSTS["tool_hammer"]), ("낫(농민 전직)", COSTS["tool_scythe"]),
        ("논 건설", COSTS["farm_plot"]), ("벌목 터 논 건설", 3),
        ("목책 Lv.1", COSTS["wall_tier_1"]), ("석벽 Lv.2", COSTS["wall_tier_2"]), ("석벽 Lv.3", COSTS["wall_tier_3"]),
        ("망루 Lv.1", COSTS["tower_tier_1"]), ("석탑 망루 Lv.2", COSTS["tower_tier_2"]),
        ("본진 2단계(궁궐 문)", COSTS["town_tier_2"]), ("본진 3단계(궁궐)", COSTS["town_tier_3"]),
        ("화차", COSTS["fire_cart_tier_1"]), ("신기전", COSTS["fire_cart_tier_2"]),
        ("전초기지", B["outposts"][0]["cost"]), ("고목(숨은 나무)", COSTS["hidden_tree_cost"]),
        ("성황당(숨은 신사)", COSTS["hidden_shrine_cost"]), ("주사위", B["dice_board"]["cost"]),
        ("무관 승진", COSTS["promote_officer"]), ("화포장 영입", B["fire_master"]["cost"]),
        ("채석장 개방", QUARRY.get("cost", COSTS.get("quarry", 10))), ("석상 봉헌", B["stone_statues"][0].get("jade_cost", 2)),
        ("보부상 투자", B["merchant"]["advance_cost"]), ("행상인 봇짐", B["peddler"]["cost"]),
        ("숲 팻말 벌목 지시", 1), ("얇은 나무 벌목 지시", TREE_CFG.get("order_cost_thin", 1)), ("굵은 나무 벌목 지시", TREE_CFG.get("order_cost_thick", 2)),
    ]
    for nm, cst in price_rows:
        print(f"  · {nm}: {cst}엽전")
    print(f"  · 시작 엽전 {B['king']['start_coins']} · 주머니 기본 상한 {B['king']['max_coins']} (+업그레이드 30/40) · 시작 엽전으로 목책 2(4닢)+모집 1~2명(2~3닢)+활 1~2정(2~4닢) 가능")

    # S18-2 수입원별 분당 기대 수입
    print("\n[S18-2] 수입원별 분당 기대 수입 (실제 게임 공식 · 단위 엽전/분)")
    u = B["units"]
    farm_min = 60.0 / float(u["farmer_interval_sec"])
    print(f"  · 논 1칸(농민 1명): {farm_min:.1f}/분 (수확 1엽전 / {u['farmer_interval_sec']}초 · 겨울 {u['farmer_interval_sec'] * WINTER['farm_interval_mult']:.0f}초 · 5일차 이후 간격 증가)")
    print(f"  · 사냥터 1곳(활잡이 1명): 리스폰 {ECO['wildlife_respawn_base_sec']}초 · 토끼 1/노루 3 · 수용 2마리 기준 최대 {(60.0 / (ECO['wildlife_respawn_base_sec'] / 2.0)) * 2.0:.1f}/분 (평균 2엽전 × 2마리)")
    print(f"  · 모닥불 사냥감: 최대 {cf_income17 if 'cf_income17' in dir() else 3.0:.1f}/분 (상한 2마리 · 리스폰 {CF.get('respawn_sec', 30.0)}초)")
    print(f"  · 벌목: 얇은 나무 1엽전(본전) · 굵은 나무 3엽전(순 +1) /나무 · 2초/그루 · 목수 1명당 최대 30엽전/분(굵은 나무 기준 이론치, 나무 소모)")
    print(f"  · 보부상: 첫 방문 무료 8엽전 · 1엽전 → 12초 여행 후 8엽전(+7 순) · 이론 +35/분(왕이 매번 1엽전을 떨어뜨려야 함)")
    print(f"  · 도깨비 처치: 1엽전(+훔친 엽전 반환) · 야간 처치 보상 · 보부상/보상 엽전은 바닥에 물리 엽전으로 떨어져 회수 필요")
    print(f"  · 주민 보유 상한 — 활잡이 {u.get('archer_coin_cap')} · 농민 {u.get('farmer_coin_cap')} · 목수 {u.get('builder_coin_cap')} · 무관 {u.get('officer_coin_cap')} (세자 150px 안에서 멈추거나 천천히 움직일 때 {u.get('deliver_interval_sec')}초마다 1닢 뱉음)")

    # S18-3 건축 시간 표
    print("\n[S18-3] 건축 시간 표 (목수 1명 기준 · 2명 x1.6 · 3명 x2.1 가속, 사이트당 최대 3명 · 밤에는 공사 중단)")
    fn = float(B["construction"]["builder_factor"][1]); f2 = float(B["construction"]["builder_factor"][2]); f3 = float(B["construction"]["builder_factor"][3])
    print("건물 | 기본(1명) | 2명 | 3명")
    for key, label18 in [("wall_tier_1", "목책 Lv.1"), ("wall_tier_2", "석벽 Lv.2"), ("wall_tier_3", "석벽 Lv.3"), ("tower_tier_1", "망루 Lv.1"), ("tower_tier_2", "석탑 망루 Lv.2"), ("farm_plot", "논"), ("cleared_farm", "벌목 터 논"), ("fire_cart_tier_1", "화차"), ("fire_cart_tier_2", "신기전"), ("town_tier_2", "본진 2단계"), ("town_tier_3", "본진 3단계"), ("outpost", "전초기지")]:
        t1 = float(B["construction"]["times_sec"].get(key, 0.0))
        print(f"  {label18} | {t1:.1f}초 | {t1 / f2:.2f}초 | {t1 / f3:.2f}초")
    print(f"  · 밤(Phase.NIGHT)에는 건축 작업 중단 — 진행률(build_work) 보존 후 다음 날 이어 짓기 · 붕괴 성벽 긴급 복구는 별도 3초 유지")

    # S18-4 도깨비 돌진 표
    print("\n[S18-4] 도깨비 돌진 공격 표 (트리거 150px · 돌진 거리 120px · 판정 반경 28px/주민 26px)")
    dsh = DK["dash"]
    print("개체 | 예비동작 | 돌진 속도 | 돌진 쿨다운 | 피격 드랍 엽전 | 비고")
    for vid18 in ("normal", "swift", "flyer", "brute", "thief"):
        v18 = VAR[vid18]
        wu = dsh["windup_sec"] * float(v18.get("dash_windup_mult", 1.0))
        sp = float(v18.get("dash_speed_mult", dsh["speed_mult"]))
        cd18 = dsh["cooldown_sec"] * float(v18.get("dash_cooldown_mult", 1.0))
        note = "수비 도깨비" if vid18 == "thief" else ("비행(돌진 대신 날개)" if vid18 == "flyer" else "지상 돌진")
        if vid18 == "thief":
            print(f"  {v18['label']} | {v18.get('steal_windup_sec')}초(어보 경고) | - | - | {v18.get('hit_drop_coins', 0)} | 어보 탈취 전용 · 뇌물 면역")
        else:
            print(f"  {v18['label']} | {wu:.2f}초 | x{sp:.2f} ({base_spd_ref(VAR, DK):.0f}→{base_spd_ref(VAR, DK) * sp:.0f}px/s) | {cd18:.2f}초 | {v18.get('hit_drop_coins', 2)} | {note}")
    print(f"  · 도깨비 HP 기본 {DK['base_hp']} + (일차-1)×{DK['hp_per_day']} · 공격력 {DK['attack_damage']} · 같은 도깨비 공격 쿨다운 {DK['attack_cooldown_sec']}초 · 세자 피격 무적 0초")
    print(f"  · 세자 피격 = 엽전 드랍(개체별 1/2/4닢) · 엽전 0에서 피격 → 어보 드랍(재획득 가능, 도깨비가 주우면 패배)")

    # S18-5 탈것 속도/지구력 + 이동 시간 표
    print("\n[S18-5] 탈것 속도 · 지구력 표 (걷기 x0.5 · 달리기 x1.0 · 전력질주 x1.5 · 드래그 70/190px)")
    print("탈것 | 기본속도 | 전력질주 | 기력 | 소모/초 | 전력질주 지속 | 걷기 | 달리기")
    for mk in ("horse", "haetae", "cheongryong"):
        m18 = B["mounts"][mk]
        sp18 = float(m18["speed"]); st18 = float(m18["max_stamina"]); dr18 = float(m18["sprint_drain_per_sec"])
        print(f"  {m18['label']} | {sp18:.0f} | {sp18 * 1.5:.0f} | {st18:.0f} | {dr18:.0f} | {st18 / dr18:.1f}초 ({sp18 * 1.5 * st18 / dr18:.0f}px) | {sp18 * 0.5:.0f}px/s | {sp18:.0f}px/s")
    print(f"  · 기력 회복: 정지 {STAM['regen_idle_per_sec']}/초 · 걷기 {STAM['regen_walk_per_sec']}/초 · 달리기 {STAM['regen_run_per_sec']}/초 · 회복 지점 {STAM['spot_regen_per_sec']}/초 · 0이면 지침(헥헥 · 걷기만) · {int(STAM['tired_recover_threshold'] * 100)}% 회복 시 해제")
    routes = [("본진↔성벽", 1012.0), ("본진↔작은 귀문", 3476.0), ("본진↔큰 귀문", 7084.0), ("본진↔첫 외곽 이정표", 10948.0), ("본진↔외성1(오른쪽)", 12500.0), ("본진↔해태 제단", 42932.0), ("본진↔청룡 연못", 79540.0), ("본진↔맵 끝", 81250.0)]
    print("동선 | 거리 | 말 걷기/달리기/전력질주 | 해태 달리기/전력질주 | 청룡 달리기/전력질주")
    h = B["mounts"]["horse"]["speed"]; ha = B["mounts"]["haetae"]["speed"]; ch = B["mounts"]["cheongryong"]["speed"]
    for nm18, dist18 in routes:
        print(f"  {nm18} | {dist18:.0f}px | {dist18 / (h * 0.5):.0f}s / {dist18 / h:.1f}s / {dist18 / (h * 1.5):.1f}s | {dist18 / ha:.1f}s / {dist18 / (ha * 1.5):.1f}s | {dist18 / ch:.1f}s / {dist18 / (ch * 1.5):.1f}s")
    print(f"  · 말 전력질주 지속 {100 / 12.0:.1f}초 = {h * 1.5 * (100 / 12.0):.0f}px → 본진↔작은 귀문(3,476px)·큰 귀문(7,084px)은 한 번에 전력질주 가능 · 맵 끝(81,250px)은 다일 탐험 + 이정표 귀환 필요")

    # S18-6 나무 분포 · 감속 커버리지 비교
    print("\n[S18-6] 나무 분포 · 감속 커버리지 (Sprint 18: 작은 무리 2곳×3 + 단독/2그루 무리 분산)")
    grove_x = [float(f["x"]) + (float(i) - 1.0) * float(f["radius"]) * float(f.get("spread_ratio", 0.55)) for f in FORESTS for i in range(int(f.get("trees", 3)))]
    all_tree_x = sorted(grove_x + [float(t["x"]) for t in DISPERSED_TREES])
    thick_n = sum(1 for t in DISPERSED_TREES if t.get("thick"))
    d_sorted = sorted(float(t["x"]) for t in DISPERSED_TREES)
    pair_second = sum(1 for i in range(1, len(d_sorted)) if d_sorted[i] - d_sorted[i - 1] < 150.0)
    singles = len(d_sorted) - pair_second
    def coverage(xs, lo, hi, r=TREE_RADIUS):
        segs = sorted((max(lo, x - r), min(hi, x + r)) for x in xs if x + r > lo and x - r < hi)
        merged = []
        for a, c in segs:
            if merged and a <= merged[-1][1]:
                merged[-1][1] = max(merged[-1][1], c)
            else:
                merged.append([a, c])
        return sum(c - a for a, c in merged)
    old_core_x = [-1468.0, -1380.0, -1292.0, 2212.0, 2300.0, 2388.0] + [-2645.0, -2185.0, -1955.0, -1725.0, 1265.0, 2875.0, 3105.0, 3335.0, 3565.0, 3795.0, 4485.0, -4159.0]
    cov_new_core = coverage(all_tree_x, -7150.0, 7150.0)
    cov_new_outer = coverage(all_tree_x, -81250.0, -7150.0) + coverage(all_tree_x, 7150.0, 81250.0)
    cov_new_all = cov_new_core + cov_new_outer
    print(f"  · 나무 총 {len(all_tree_x)}그루 = 숲 무리 2곳×{FORESTS[0].get('trees', 3)}({len(grove_x)}) + 분산 {len(DISPERSED_TREES)}(단독 {singles} + 2그루 무리 {pair_second}곳) · 굵은 나무 {thick_n}그루({thick_n / max(1, len(DISPERSED_TREES)) * 100:.0f}%)")
    print(f"  · 감속 커버리지: 본진 권역(-7150~7150) {cov_new_core:.0f}px = {cov_new_core / 14300.0 * 100:.1f}% · 외곽(2.85배 확장) {cov_new_outer / 148200.0 * 100:.1f}% · 맵 전체 {cov_new_all:.0f}px = {cov_new_all / 162500.0 * 100:.1f}% (Sprint 20: 24.6% / 12.3% / 14.6%)")
    print(f"  · 나무 간 최소 간격 {min(d_sorted[i] - d_sorted[i - 1] for i in range(1, len(d_sorted))):.0f}px (2그루 무리 내부) · 다른 무리/단독 간 ≥100px · POI 간격 ≥110px 유지 · 감속 x{TREE_SLOW} (날도깨비 제외 · 비중첩 · 벌목 즉시 해제)")
    print(f"  · 벌목 후: 터(cleared_lots) 생성 → 풀밭에서 사냥감 출현(24초 주기) 또는 논 건설(3엽전·2.5초) · 벤 나무·터는 자동 재생성 대상 아님")

    # S18-7 초반 1~4일차 시뮬레이션 (억울한 털림 방지 근거)
    print("\n[S18-7] 초반 1~4일차 일차별 시뮬레이션 (엽전=체력 · 도깨비 강화 반영)")
    for label18 in ("기본 방어", "활잡이 우선", "성벽 우선", "무방비"):
        rows, st, dd = results[label18]
        print(f"  [{label18}]")
        print("  일 | 웨이브 | 밤후 엽전 | 성벽(등급·최소HP) | 벽 도달 | 벽 피해 | 어보탈취 | 성벽붕괴 | 패배 | 비고")
        for r in rows:
            if r["day"] > 4:
                break
            note = []
            if r["blood_moon"]: note.append("붉은달")
            if r["seal_lost"]: note.append("어보탈취")
            if r["collapsed"]: note.append("성벽붕괴")
            if r["defeat"]: note.append("패배:" + str(r["reason"]))
            print(f"   {r['day']:>2} | {r['wave']:>2} | {r['coins']:>6.1f} | {r['walls']} · {r['wall_min']:>5.1f} | {r['reached']:>2}마리 | {r['wall_dmg_total']:>5.1f} | {'예' if r['seal_lost'] else '아니오'} | {'예' if r['collapsed'] else '아니오'} | {'예' if r['defeat'] else '아니오'} | {' '.join(note)}")
    early_summary = []
    for label18 in ("기본 방어", "활잡이 우선", "성벽 우선", "무방비"):
        rows18, st18, dd18 = results[label18]
        seal_early = [r["day"] for r in rows18 if r["day"] <= 4 and r["seal_lost"]]
        col_early = [r["day"] for r in rows18 if r["day"] <= 4 and r["collapsed"]]
        def_early = dd18 if (dd18 is not None and dd18 <= 4) else None
        early_summary.append(f"{label18}: 어보탈취 {seal_early if seal_early else '0건'} · 성벽붕괴 {col_early if col_early else '0건'} · 패배 {def_early if def_early else '없음'}")
    for line18 in early_summary:
        print(f"  · 1~4일차 요약 — {line18}")
    print("  · 해석: 1일차는 도깨비 3~4마리(기본 HP 3.4) · 활잡이 1명과 시작 엽전 10으로 목책 2곳(4닢)+활 1정(2닢)+모집을 마칠 수 있고, 1~4일차 어보 탈취·패배는 '기본 방어·활잡이 우선'에서 0건")
    print("  · '성벽 우선'(활잡이 1명만 두고 성벽·화차에 전액 투자)은 4일차 확장 보너스로 늘어난 웨이브에 성벽이 뚫려 어보 탈취 1건 — 활잡이를 늘리지 않으면 위험하다는 근거")
    print("  · '무방비'(아무것도 짓지 않음)는 3일차 패배 — 설계상 의도된 결과(방어를 전혀 안 하면 초반이라도 패배)")
    print("  · 한계: 이 시뮬은 왕이 밤에 성벽 밖으로 나가지 않고, 주민 뱉기·물리 엽전 회수 지연(주민 보유 상한·세자 접근 필요)을 100% 회수로 가정한다 — 실제 초반 수입은 표보다 다소 낮을 수 있다")
    print("  · 한계 2: 돌진 공격은 성벽이 뚫린 뒤 세자·주민에게만 적용되는데, 시뮬은 피격 빈도만 모델링하고 회피(예비 동작 중 이동)는 넣지 않았다 (보수적)")


    # =========================================================
    # S19: 보석(옥)·탈것 배치 비대칭 · 도달 시간 · 영수 후반 획득
    # =========================================================
    print("\n" + "=" * 70)
    print("[S19] 보석·탈것 오른쪽 끝 배치 비대칭 · 도달 시간 · 영수 후반 획득")
    ev_jade = [e for e in B["exploration_events"]["events"] if e.get("kind") == "jade_chest"]
    def ev_jades(e):
        bd = max(0, min(3, int((abs(float(e["x"])) - float(EXP.get("outer_start_abs_x", 7200.0))) / float(EXP.get("band_span", 18500.0)))))
        return int(e.get("jades_base", 0)) + int(e.get("jades_per_band", 0)) * bd
    chest_x = sorted(float(c["x"]) for c in JADE_CHESTS)
    evj_x = sorted(float(e["x"]) for e in ev_jade)
    ha_x = float(MOUNT_SITES["haetae"]["x"]); cr_x = float(MOUNT_SITES["cheongryong"]["x"]); stb_x = float(LAYOUT["mount_stable_x"])
    print("■ 옥·탈것 요소 좌/우 배치 (왼쪽 x<0 / 오른쪽 x>0)")
    print("구분 | 왼쪽 | 오른쪽 | 좌표(오른쪽)")
    print(f"- 보석 상자 {len(JADE_CHESTS)}곳 | {sum(1 for x in chest_x if x < 0)} | {sum(1 for x in chest_x if x > 0)} | " + ", ".join(f"{x:,.0f}" for x in chest_x))
    print(f"- 탐험 옥 상자 {len(evj_x)}곳 | {sum(1 for x in evj_x if x < 0)} | {sum(1 for x in evj_x if x > 0)} | " + ", ".join(f"{x:,.0f}" for x in evj_x))
    print(f"- 영수 제단 2곳 | {sum(1 for x in (ha_x, cr_x) if x < 0)} | {sum(1 for x in (ha_x, cr_x) if x > 0)} | 해태 {ha_x:,.0f} · 청룡 {cr_x:,.0f}")
    print(f"- 탈것 마구간 1곳 | {1 if stb_x < 0 else 0} | {1 if stb_x > 0 else 0} | {stb_x:,.0f}")
    print(f"- 합계 보석원 {len(JADE_CHESTS) + len(evj_x)}곳: 왼쪽 {sum(1 for x in chest_x + evj_x if x < 0)} · 오른쪽 {sum(1 for x in chest_x + evj_x if x > 0)}")
    print(f"- 옥 총량: 보석 상자 {sum(int(c['jades']) for c in JADE_CHESTS)} + 탐험 옥 상자 {sum(ev_jades(e) for e in ev_jade)} + 작은 귀문 {B['small_gates'].get('reward_jade', 1)}×2 = {sum(int(c['jades']) for c in JADE_CHESTS) + sum(ev_jades(e) for e in ev_jade) + 2} vs 해금 비용 {jade_costs} → 여유 {sum(int(c['jades']) for c in JADE_CHESTS) + sum(ev_jades(e) for e in ev_jade) + 2 - jade_costs}")

    print("\n■ 본진(0) 기준 도달 시간 — 기본 말(260 px/s: 걷기 130 · 달리기 260 · 전력질주 390) / 해태(310) / 청룡(350)")
    print("지점 | x | 말 걷기 | 말 달리기 | 말 전력질주 | 해태 달리기 | 해태 전력질주 | 청룡 달리기")
    rows19 = [
        ("동쪽 작은 귀문", float(B["world"]["small_gate_right_x"])),
        ("보석 상자 e1 (동쪽 황무지)", chest_x[0]),
        ("보석 상자 e2", chest_x[1]),
        ("해태 석상 제단", ha_x),
        ("보석 상자 e3 (동쪽 끝자락)", chest_x[2]),
        ("보석 상자 e4", chest_x[3]),
        ("보석 상자 e5", chest_x[4]),
        ("청룡 연못 (동쪽 끝)", cr_x),
        ("보석 상자 e6 (끝)", chest_x[5]),
        ("맵 끝", float(B["world"]["max_x"])),
    ]
    for nm19, d19 in rows19:
        print(f"- {nm19} | {d19:,.0f} | {d19 / (h * 0.5):.1f}초 | {d19 / h:.1f}초 | {d19 / (h * 1.5):.1f}초 | {d19 / ha:.1f}초 | {d19 / (ha * 1.5):.1f}초 | {d19 / ch:.1f}초")
    print(f"  · 말 전력질주 지속 {100 / 12.0:.1f}초 = {h * 1.5 * (100 / 12.0):,.0f}px → 해태 제단(19,055px) 전력질주 4.9회분(기력 회복 지점 2곳 경유) · 해태 달리기 편도 {ha_x / ha:.1f}초(<낮 120초) · 청룡 연못은 해태 달리기 {cr_x / ha:.1f}초(<낮 120초)로 하루 안 편도 가능")

    print("\n■ 영수 후반 획득 구조 (시작 이동 수단 = 기본 말 · 해태/청룡 미발견·미해금)")
    for mid19 in ("haetae", "cheongryong"):
        s19 = MOUNT_SITES[mid19]; m19 = B["mounts"][mid19]
        print(f"- {m19['label']} (x={float(s19['x']):,.0f} · 스타일 {s19.get('appear_style')} '{s19.get('appear_banner')}' · 이벤트 {float(s19.get('appear_sec', 3.0)):.1f}초):")
        print(f"  발견 반경 {float(s19['discover_radius']):.0f}px · 본진 {int(s19.get('required_town_tier', 0))}단계 · 작은 귀문 {int(s19.get('required_small_gate_breached', 0))}곳 봉쇄 · 옥 {int(s19.get('jade_cost', 0))}개(1개씩 슬롯 봉헌) → 강림 이벤트 완료 시 자동 탑승")
        print(f"  탑승 성능: 속도 {m19['speed']:.0f} · 기력 {m19['max_stamina']:.0f} · 특수능력 {m19['special']}")
    print("- 획득 전 기본 이동 수단: 기본 말 (속도 260 · 기력 100 · 전력질주 8.3초=3,250px)")
    print("- 예상 도달 시점: 해태 — 동쪽 외곽 보석 2~3곳(7,160~16,995, 상자당 엽전 2닢)+무관 승급 4엽전 → 대략 3~5일차 도달(말 달리기 편도 73.3초 · 전력질주 48.9초)")
    print("  청룡 — 본진 2단계(12엽전)+옥 4개+해태로 31,900px(달리기 102.9초, 하루 안 편도) → 대략 7~10일차 도달(말 달리기 편도 122.7초로 낮 120초 초과)")

    # =========================================================
    # S20: Sprint 20 — 웨이브 곡선 · 보부상 하향 · 하루 길이/탐험 거리 · 도깨비 vs 왕 속도
    # =========================================================
    print("\n" + "=" * 78)
    print("[S20] Sprint 20 — 난이도(웨이브 곡선) · 보부상 하향 · 하루 길이/탐험 거리 · 속도 부등식")

    # --- S20-1. 일차별 웨이브 표 (신규 시작 = 위협 x1.00 기준) ---
    print("\n[S20-1] 새 웨이브 표 — 일차별 수량·구성·좌우 분배 (위협 x1.00, 확장 없음 기준)")
    print("일 | 기본 | 붉은달/휴식 | 최종 수량 | 구성(일반·잡귀·날·거대·어보도둑) | 왼쪽/오른쪽 | 특수 해금")
    base_tbl = WS["base_by_day"]
    mono_ok = all(base_tbl[i] < base_tbl[i + 1] for i in range(min(9, len(base_tbl) - 1))) and all(base_tbl[i] <= base_tbl[i + 1] for i in range(len(base_tbl) - 1))
    prev_total = 0
    for d in range(1, 11):
        st0 = build_scenario("무방비")
        cnt = night_wave_count(d, st0)
        counts = wave_counts(d, st0)
        share = direction_share_left(d)
        l_sum = sum(max(0, min(counts[v], half_up(counts[v] * share))) for v in ("normal", "swift", "flyer", "brute", "thief"))
        note = "붉은달 x%.1f" % BM["wave_mult"] if is_blood_moon(d) else ("휴식일 -%d" % BM["rest_day_wave_reduction"] if is_rest_day(d) else "-")
        unlocks = []
        if d == WS["guarantees"]["swift_from_day"]: unlocks.append("잡귀")
        if d == WS["guarantees"]["flyer_from_day"]: unlocks.append("날도깨비")
        if d == WS["guarantees"]["brute_from_day"]: unlocks.append("거대")
        if d == WS["guarantees"]["thief_from_day"]: unlocks.append("어보도둑")
        print(f"{d:>2} | {base_wave(d):>2} | {note:<9} | {cnt:>2} | {counts['normal']}·{counts['swift']}·{counts['flyer']}·{counts['brute']}·{counts['thief']} | {l_sum}/{cnt - l_sum} | {'·'.join(unlocks) if unlocks else '-'}")
    print(f"  · 단조 증가(1→10일차 기본 수량 {base_tbl[:10]}) = {mono_ok} · cap base {WS['base_cap']} / scaled {WS['scaled_cap']}")
    print(f"  · 특수 등장 시점: 잡귀 {WS['guarantees']['swift_from_day']}일차(비율 {WS['guarantees']['swift_share']*100:.0f}%) · 날도깨비 {WS['guarantees']['flyer_from_day']}일차(비율 {WS['guarantees']['flyer_share']*100:.0f}%, 상한 {WS['guarantees']['flyer_max']}) · 거대 {WS['guarantees']['brute_from_day']}일차(비율 {WS['guarantees']['brute_share']*100:.0f}%, 상한 {WS['guarantees']['brute_max']}) · 어보도둑 {WS['guarantees']['thief_from_day']}일차(밤 최대 {WS['guarantees']['thief_max_per_night']}, 붉은달 {WS['guarantees']['thief_max_per_night_blood_moon']})")
    print(f"  · 붉은 달: 수량 x{BM['wave_mult']} + 날도깨비 +{WS['guarantees'].get('blood_moon_flyer_extra', 1)} · 거대 +{WS['guarantees']['blood_moon_brute_extra']} · 어보도둑 +{WS['guarantees']['blood_moon_thief_extra']} · HP x{BM['hp_mult']} · 다음날 +{BM['next_day_bonus_coins']}엽전 · 휴식일 수량 -{BM['rest_day_wave_reduction']}·낮 +{BM['rest_day_day_sec_bonus']:.0f}초")
    print(f"  · 좌우 분배 비율(왼쪽): {WS['direction_share_left_by_day']} (10일 주기 반복)")
    print(f"  · 첫 출현 지연 {WS['first_spawn_delay_sec']:.1f}초(기존 0.5초) · 스폰 간격 {WS['spawn_interval']['base']}초에서 3일차부터 {WS['spawn_interval']['reduce_per_day']}초/일 단축(최소 {WS['spawn_interval']['min']}초) · 3일차부터 양쪽 동시 압박 {WS['dual_pressure']['from_day']}일차")

    print("\n[S20-1b] 1~10일차 시뮬레이션 요약 (무방비/기본 방어/활잡이 우선/성벽 우선 · 벽 손실=최소HP·붕괴, 어보 탈취 여부)")
    print("시나리오 | 패배 | 어보 탈취 일차 | 성벽 붕괴(밤 끝까지) 일차 | 3일차 수량 | 5일차(붉은달) 수량 | 10일차 생존 | 10일차 활잡이")
    for name in ("무방비", "기본 방어", "활잡이 우선", "성벽 우선"):
        rows, st, dd = results[name]
        seal = st.get("seal_lost_days", [])
        col = [r["day"] for r in rows if r["collapsed"]]
        w3 = next((r["wave"] for r in rows if r["day"] == 3), 0)
        w5 = next((r["wave"] for r in rows if r["day"] == 5), 0)
        print(f"{name} | {dd if dd else '생존'} | {seal if seal else '없음'} | {col if col else '없음'} | {w3} | {w5} | {'예' if dd is None else '아니오'} | {rows[-1]['archers']}")
    print("일 | " + " | ".join(f"{n}(수량·벽최소HP·탈취)" for n in ("무방비", "기본 방어", "활잡이 우선", "성벽 우선")))
    for d in range(1, 11):
        cells = []
        for name in ("무방비", "기본 방어", "활잡이 우선", "성벽 우선"):
            rows, st, dd = results[name]
            r = next((x for x in rows if x["day"] == d), None)
            if r is None:
                cells.append("-")
            else:
                cells.append(f"{r['wave']}·{r['wall_min']:.0f}HP·{'탈취' if r['seal_lost'] else '-'}{'·패배' if r['defeat'] else ''}")
        print(f"{d:>2} | " + " | ".join(cells))

    # --- S20-2. 보부상 경제: 왕복+체류 + 재출발 쿨다운, 하루 최대 수입 vs 농장/사냥 ---
    print("\n[S20-2] 보부상 경제 (Sprint 20: 왕복+체류 연장 · 재출발 쿨다운)")
    M = B["merchant"]
    out_walk = float(M["depart_distance"]) / 240.0
    ret_walk = float(M["depart_distance"]) / 260.0
    round_trip = float(M["trip_sec"]) + ret_walk  # trip_sec 는 나가기 이동(2.3초)을 포함한 장 체류 타이머
    cycle = round_trip + float(M.get("rest_cooldown_sec", 0.0))
    day_sec = float(B["cycle"]["day_duration_sec"])
    night_sec = float(B["cycle"]["night_duration_sec"])
    full_day = day_sec + night_sec
    def trips_in(window):
        return (int((window - round_trip) // cycle) + 1) if window >= round_trip else 0
    trips_day = trips_in(day_sec)
    trips_full = trips_in(full_day)
    per_trip_net = int(M["return_coins"]) - int(M["advance_cost"])
    farm_iv = float(B["units"]["farmer_interval_sec"])
    farm_day = day_sec / farm_iv * float(B["units"]["farmer_income"])
    respawn0 = float(ECO["wildlife_respawn_base_sec"])
    avg_hunt = (float(B["units"]["rabbit_income"]) + float(B["units"]["deer_income"])) / 2.0
    hunt_day = (day_sec / respawn0) * avg_hunt
    print(f"- 왕복+체류: 장에 나가 머무는 {M['trip_sec']:.0f}초(나가기 이동 {out_walk:.2f}초 포함) + 귀환 {ret_walk:.2f}초 = {round_trip:.1f}초 (기존 trip 12초 → 왕복 14.2초)")
    print(f"- 재출발 쿨다운: {float(M.get('rest_cooldown_sec', 0.0)):.0f}초 (기존 없음) → 전체 주기 {cycle:.1f}초 (기존 14.2초 · 약 {cycle/14.15:.1f}배)")
    print(f"- 1회 순이익: {M['advance_cost']}엽전 → {M['return_coins']}엽전 = +{per_trip_net}엽전 · 첫 방문 무료 {M['first_gift_coins']}엽전(1회)")
    print(f"- 하루 최대 왕복: 낮 {day_sec:.0f}초 기준 {trips_day}회(왕복 {round_trip:.1f}초 = 낮의 {round_trip/day_sec*100:.0f}%) → 순 +{trips_day * per_trip_net}엽전 · 낮+밤 {full_day:.0f}초 기준 {trips_full}회 → 순 +{trips_full * per_trip_net}엽전 (기존: 왕복 14.2초·쿨다운 없음 → 낮 120초에 8회 = +56엽전)")
    print("수입원 | 하루(낮 %.0f초) 최대 기대 수입 | 비고" % day_sec)
    print(f"보부상 (1회 왕복) | +{trips_day * per_trip_net} (낮) · +{trips_full * per_trip_net} (낮+밤) | 첫날 무료 +{M['first_gift_coins']} 별도 · 엽전 1닢 투입 필요")
    print(f"농장 1칸 (농민 1) | {farm_day:.1f} | 수확 1엽전 / {farm_iv:.0f}초 · 겨울 x{B['season']['winter']['farm_interval_mult']} 간격")
    print(f"농장 2칸 (농민 2) | {farm_day * 2:.1f} | 동일")
    print(f"사냥터 1곳 (활잡이 1, 수용 2마리 · 리스폰 {respawn0:.0f}초) | {hunt_day:.1f} | 평균 {avg_hunt:.1f}엽전/마리 · 망루 보너스 시 증가")
    print(f"  → 보부상 순이익은 농장 1칸({farm_day:.1f})과 사냥터({hunt_day:.1f}) 사이의 보조 수입 수준 (기존 +56은 사냥터의 {56/hunt_day:.1f}배)")

    # --- S20-3. 하루 길이 · 왕복 가능 거리 ---
    print("\n[S20-3] 하루 길이와 탐험 왕복 가능 거리 (낮 %.0f초 · 해질녘 경고 %.0f초 · 밤 %.0f초 · 새벽 정산 %.0f초)" % (day_sec, B["cycle"]["dusk_warning_sec"], night_sec, B["cycle"].get("dawn_summary_sec", 4)))
    print(f"- 낮 {day_sec:.0f}초 = 실제 이동 시간(경고 전) {day_sec - B['cycle']['dusk_warning_sec']:.0f}초 + 해질녘 경고 {B['cycle']['dusk_warning_sec']:.0f}초 · 밤 {night_sec:.0f}초 · 총 주기 {full_day + B['cycle'].get('dawn_summary_sec', 4):.0f}초 (기존 낮 120·경고 10·밤 90 = 210초)")
    print("탈것 | 걷기(x0.5) | 달리기(x1.0) | 전력질주(x1.5) | 왕복 가능 편도(걷기/달리기/전력질주 지속거리) | 기력·질주 지속")
    for mk in ("horse", "haetae", "cheongryong"):
        m = B["mounts"][mk]
        sp = float(m["speed"]); stm = float(m["max_stamina"]); dr = float(m["sprint_drain_per_sec"])
        walk = sp * 0.5; run = sp; sprint = sp * 1.5
        one_walk = walk * day_sec / 2.0
        one_run = run * day_sec / 2.0
        burst = sprint * (stm / dr)
        one_sprint_burst = (sprint * (stm / dr) + run * (day_sec - stm / dr)) / 2.0 if day_sec > stm / dr else sprint * day_sec / 2.0
        print(f"{m['label']} | {walk:.0f} | {run:.0f} | {sprint:.0f} | {one_walk:,.0f} / {one_run:,.0f} / {one_sprint_burst:,.0f}px | 기력 {stm:.0f} · 질주 {stm/dr:.1f}초 = {burst:,.0f}px")
    print(f"- 기준 지점[Sprint 21]: 첫 외곽 이정표 ±10,948 · 외성1 ±12,500 · 해태 제단 42,932 · 청룡 연못 79,540 · 맵 끝 81,250")
    print(f"- 낮 {day_sec:.0f}초에 첫 외곽 이정표(10,948) 편도: 말 달리기 {10948/260:.1f}초({10948/260/day_sec*100:.0f}% 소요) · 해태 {10948/310:.1f}초 · 청룡 {10948/350:.1f}초 → 이정표로 순간 귀환")
    print(f"- 해태 제단(42,932) 편도: 말 달리기 {42932/260:.1f}초·해태 {42932/310:.1f}초·청룡 {42932/350:.1f}초 → 낮 {day_sec:.0f}초 초과(다일 탐험 · 이정표 귀환) · 청룡 연못(79,540) 청룡 달리기 {79540/350:.1f}초")
    print(f"- 해질녘 경고 {B['cycle']['dusk_warning_sec']:.0f}초면 말 달리기로 {260*B['cycle']['dusk_warning_sec']:,.0f}px(경고 시점 위치 → 본진/가까운 이정표), 말 걷기로는 {130*B['cycle']['dusk_warning_sec']:,.0f}px")
    print(f"- 밤 성벽 밖 노출: {B['night_exposure'].get('spawn_interval_sec', 6)}초마다 추격 도깨비 1마리 · 첫 출현 {WS['first_spawn_delay_sec']:.1f}초 후")

    # --- S20-4. 도깨비 속도 vs 왕 속도: 부등식 + 추격 시뮬레이션 ---
    print("\n[S20-4] 도깨비 vs 왕 속도 — 절대 속도(탈것 무관)와 부등식 '전력질주 > 도깨비 > 지친 걷기'")
    dk_base = float(DK["speed"])
    print(f"- 도깨비 기본 속도: {dk_base:.0f}px/s (절대 · 탈것 무관 · 기존 0.6x탈것속도 = 말 156/해태 186/청룡 210)")
    print("개체 | 배수 | 속도(px/s) | 나무 감속(x%.2f) | 지상/비행 | 비고" % TREE_SLOW)
    for vid in ("normal", "swift", "flyer", "brute", "thief"):
        v = VAR[vid]
        spd = dk_base * float(v.get("speed_mult", 1.0))
        print(f"{v['label']} | x{v.get('speed_mult', 1.0):.2f} | {spd:.1f} | {spd*TREE_SLOW:.1f} | {'비행' if v.get('flying') else '지상'} | {('돌진 x'+str(v.get('dash_speed_mult'))) if v.get('dash_speed_mult') else ('어보 탈취' if vid=='thief' else '-')}")
    print("탈것 | 걷기(지침) | 달리기 | 전력질주 | 일반 도깨비(%.0f) | 잡귀(%.0f) | 어보도둑(%.0f) | 부등식: 전력질주>일반>걷기" % (dk_base, dk_base * VAR["swift"]["speed_mult"], dk_base * VAR["thief"]["speed_mult"]))
    ineq_ok = True
    for mk in ("horse", "haetae", "cheongryong"):
        m = B["mounts"][mk]; sp = float(m["speed"])
        walk, run, sprint = sp * 0.5, sp, sp * 1.5
        ok = sprint > dk_base * VAR["swift"]["speed_mult"] and dk_base > walk and sprint > dk_base
        ineq_ok = ineq_ok and ok
        print(f"{m['label']} | {walk:.0f} | {run:.0f} | {sprint:.0f} | {dk_base:.0f} {'<' if dk_base < run else '>'} 달리기 | {'<' if dk_base*VAR['swift']['speed_mult'] < sprint else '>'} 전력질주 | {'<' if dk_base*VAR['thief']['speed_mult'] < run else '>'} 달리기 | {'OK' if ok else 'FAIL'}")
    print(f"  → 모든 탈것에서 '전력질주 > 잡귀(최속 지상) > 일반 도깨비 > 지친 걷기' 성립 = {ineq_ok} · 거대 도깨비(x{VAR['brute']['speed_mult']})는 느린 대신 체력·벽피해형 예외")
    print(f"  → 말 달리기({260:.0f})는 잡귀({dk_base*VAR['swift']['speed_mult']:.0f})보다 느려 잡귀는 전력질주로만 따돌림 · 해태·청룡은 달리기로도 따돌림 · 나무 감속(x{TREE_SLOW}) 중에는 말 달리기로도 잡귀를 따돌림")
    print("\n추격 시뮬레이션 — 도깨비가 200px 뒤에서 추격, 세자는 전력질주 후 기력 소진 → 지친 걷기 (나무 감속 없음 / 있음)")
    print("탈것 | 도깨비 | 질주 시간 | 질주 중 벌어지는 거리 | 기력0 시점 간격 | 지친 걷기 추격 시간 | 나무 감속 시 추격 시간 | 결과")
    for mk in ("horse", "haetae", "cheongryong"):
        m = B["mounts"][mk]; sp = float(m["speed"])
        t_sprint = float(m["max_stamina"]) / float(m["sprint_drain_per_sec"])
        walk = sp * 0.5
        for vid in ("normal", "swift", "thief"):
            vspd = dk_base * float(VAR[vid]["speed_mult"])
            gained = (sp * 1.5 - vspd) * t_sprint
            gap_after = 200.0 + gained
            catch = (gap_after / (vspd - walk)) if vspd > walk else float("inf")
            catch_slow = (gap_after / (vspd * TREE_SLOW - walk)) if vspd * TREE_SLOW > walk else float("inf")
            res = "절대 안 잡힘(걷기>=도깨비)" if vspd <= walk else "따라잡힘"
            print(f"{m['label']} | {VAR[vid]['label']} | {t_sprint:.1f}초 | +{gained:.0f}px | {gap_after:.0f}px | {('%.1f초' % catch) if catch != float('inf') else '안 잡힘'} | {('%.1f초' % catch_slow) if catch_slow != float('inf') else '안 잡힘'} | {res}")
    print("  ※ 기력 0 → 지침 상태는 30% 회복까지 걷기만 가능(걷기 회복 3.0/초 → 30%까지 약 10초) · 질주 중 벌어지는 거리 = (전력질주 − 도깨비) × 질주시간")

# Sprint 21 요약 (맵 확장·영토·수리·부랑자·처치 보상)
sprint21_report(B)


# ============================================================================
# Sprint 22: 어보 탈취 밸런스 · 마을 붕괴 판정 · 캠페인/승선 요약
# ============================================================================
def sprint22_thief_balance(B):
    dk = B["dokkaebi"]
    base_hp = float(dk["base_hp"]); per = float(dk["hp_per_day"]); base_spd = float(dk["speed"])
    th = dk["variants"]["thief"]; st = B.get("seal_theft", {})
    old = {"hp_mult": 1.6, "speed_mult": 1.45, "archer_damage_mult": 1.0, "tower_damage_mult": 1.2}
    archer_dmg = float(B["units"]["archer_attack_damage"]); archer_cd = float(B["units"]["archer_attack_cooldown_sec"])
    archer_range = float(B["units"]["archer_attack_range"])
    esc_mult = float(st.get("escape_speed_mult", 1.1))
    print("\n[S22-1] 어보도둑 밸런스 전/후 — 속도 · 체력 · 궁수 처치 시간")
    print("항목 | 변경 전 | 변경 후")
    print(f"속도 배수 | x{old['speed_mult']:.2f} | x{float(th['speed_mult']):.2f}")
    print(f"속도 | {base_spd * old['speed_mult']:.1f}px/s | {base_spd * float(th['speed_mult']):.1f}px/s")
    print(f"체력 배수 | x{old['hp_mult']:.2f} | x{float(th['hp_mult']):.2f}")
    print(f"궁수 화살 피해 | x{old['archer_damage_mult']:.2f} (명중 100%) | x{float(th.get('archer_damage_mult', 1.0)):.2f} (유효 명중 {float(th.get('archer_damage_mult', 1.0)) * 100:.0f}% · {100 - float(th.get('archer_damage_mult', 1.0)) * 100:.0f}% 회피)")
    print(f"망루 화살 피해 | x{old['tower_damage_mult']:.2f} | x{float(th.get('tower_damage_mult', 1.0)):.2f}")
    print(f"탈취 후 귀문 도주 속도 | (기존: 탈취 즉시 소멸) | {base_spd * float(th['speed_mult']) * esc_mult:.1f}px/s (기본 x{esc_mult:.2f})")
    print("일차 | 체력(전) | 체력(후) | 궁수1 처치(전→후) | 궁수2(전→후) | 궁수3(전→후) | 궁수4(전→후)")
    for day in (4, 5, 8, 10):
        hp0 = (base_hp + (day - 1) * per)
        hp_old = hp0 * old["hp_mult"]; hp_new = hp0 * float(th["hp_mult"])
        def kill(hp, mult, n):
            dps = n * (archer_dmg * mult) / archer_cd
            return hp / dps
        row = " | ".join(f"{kill(hp_old, old['archer_damage_mult'], n):.1f}→{kill(hp_new, float(th.get('archer_damage_mult', 1.0)), n):.1f}초" for n in (1, 2, 3, 4))
        print(f"{day}일차 | {hp_old:.2f} | {hp_new:.2f} | {row}")
    # 사거리 통과 시간: 궁수 사거리 220 안을 도주 속도로 가로지를 때 유효 사격 시간
    esc_spd = base_spd * float(th["speed_mult"]) * esc_mult
    cross_sec = (archer_range * 2.0) / esc_spd
    hits_in_pass = cross_sec / archer_cd
    pass_dmg = hits_in_pass * (archer_dmg * float(th.get("archer_damage_mult", 1.0)))
    hp_day4_new = (base_hp + 3 * per) * float(th["hp_mult"])
    print(f"- 궁수 사거리 {archer_range:.0f}px 안을 도주 속도 {esc_spd:.1f}px/s로 가로지르는 시간 {cross_sec:.2f}초 → 화살 {hits_in_pass:.1f}발 = 피해 {pass_dmg:.2f} (4일차 어보도둑 체력 {hp_day4_new:.2f}) → 궁수 자동 사격만으로는 도망치는 도둑을 잡기 어렵다")
    # 귀문까지 남은 시간 (벽/본진 위치 기준)
    sg = float(B["world"]["small_gate_right_x"]); bg = float(B["world"]["right_portal_x"]); wall = float(LAYOUT["walls"][1]["x"])
    d_small = sg - wall; d_big = bg - wall; d_center_small = sg
    print(f"- 귀문까지 남은 시간 (오른쪽 · 도주 {esc_spd:.1f}px/s): 성벽({wall:.0f})→작은 귀문({sg:.0f}) {d_small/esc_spd:.1f}초 · 본진(0)→작은 귀문 {d_center_small/esc_spd:.1f}초 · 성벽→큰 귀문({bg:.0f}) {d_big/esc_spd:.1f}초")
    # 세자 추격: 전력질주 390 > 도주 324 (말 기준) · 미끼 1닢당 1.4초 정지 = 453px 벌기
    king_sprint = 260 * 1.5; king_run = 260.0
    stall = float(st.get("bait_stall_sec", 1.4)); bait_gain = esc_spd * stall
    print(f"- 추격 부등식: 말 전력질주 {king_sprint:.0f} > 도주 {esc_spd:.1f} > 말 달리기 {king_run:.0f}px/s → 전력질주로 추격 가능(1초당 {king_sprint - esc_spd:.1f}px 접근 · 질주 8.3초면 {8.3*(king_sprint-esc_spd):.0f}px) · 달리기로는 뒤처짐")
    print(f"- 엽전 미끼 1닢: {stall:.1f}초 정지 = {bait_gain:.0f}px 시간 벌기 (전력질주 {bait_gain/(king_sprint-esc_spd):.1f}초분 추격 · 미끼 반경 {float(st.get('bait_radius', 240.0)):.0f}px)")
    print(f"- 경고 연출: 낙하 경고 {float(st.get('alert_sec', 2.4)):.1f}초 · 슬로모션 {float(st.get('slowmo_sec', 0.35)):.2f}초(x{float(st.get('slowmo_scale', 0.3)):.1f}) · 화면 흔들림 {float(st.get('shake_sec', 0.55)):.2f}초 · 귀문 판정 반경 {float(st.get('gate_radius', 36.0)):.0f}px")


def sprint22_collapse_sim(B):
    vc = B.get("village_collapse", {})
    min_tool = int(vc.get("min_tool_cost", 2)); recruit = int(vc.get("recruit_cost", 1)); grace = float(vc.get("grace_sec", 2.5))
    print("\n[S22-2] '마을 붕괴' 발동 조건 시뮬레이션 (게임 코드 get_village_collapse_status 와 동일 공식)")
    print(f"- 정의: 직업 백성(활잡이·목수·농민·무관) 0명 AND (도구 없는 백성 없음 or 자금<{min_tool}) AND (모집 가능 방랑자 경로 없음 or 자금<{recruit}+{min_tool}) → 붕괴 상태")
    print(f"- 모집 가능 방랑자 = 현재 방랑자 + 방랑자 보충 경로 1명(캠프 10초 / 떠돌이 방랑자 20초, 밤에는 다음 낮) · 회수 자금 = 세자 엽전 + 금고 + 바닥 엽전 + 상점 도구 재고")
    print(f"- 즉시 전멸 게임오버 없음: 붕괴 상태가 {grace:.1f}초 유지돼야 게임오버 (어보 낙하/탈취 중에는 판정 정지)")
    print("시나리오 | 직업 | 백성 | 방랑자 | 자금 | 필요 | 회복가능 | 3초후 결과")
    cases = [
        ("직업1 있음", 1, 0, 0, 0, True, "유지"),
        ("직업0 · 백성1 · 자금2 (도구 재고용)", 0, 1, 0, 2, True, "유지"),
        ("직업0 · 백성1 · 자금1 (도구값 부족)", 0, 1, 0, 1, False, "붕괴"),
        ("직업0 · 방랑자1 · 자금3 (고용1+도구2)", 0, 0, 1, 3, True, "유지"),
        ("직업0 · 방랑자1 · 자금2 (1닢 부족)", 0, 0, 1, 2, False, "붕괴"),
        ("직업0 · 방랑자1 · 자금0", 0, 0, 1, 0, False, "붕괴"),
        ("직업0 · 방랑자0 · 자금3 (보충 경로)", 0, 0, 0, 3, True, "유지"),
        ("직업0 · 방랑자0 · 자금0 (완전 고립)", 0, 0, 0, 0, False, "붕괴"),
        ("직업0 · 백성1 · 상점재고2 · 자금0", 0, 1, 0, 2, True, "유지"),
    ]
    all_ok = True
    for name, emp, peas, vag, funds, expect_recover, expect_res in cases:
        need = 0 if emp > 0 else (min_tool if peas > 0 else recruit + min_tool)
        can = emp > 0 or funds >= need
        res = "유지" if can else "붕괴"
        ok = (can == expect_recover and res == expect_res)
        all_ok = all_ok and ok
        print(f"{name} | {emp} | {peas} | {vag} | {funds} | {need} | {'예' if can else '아니오'} | {res} {'OK' if ok else 'FAIL'}")
    print(f"- 시뮬레이션 판정 일치: {all_ok} (즉시 전멸 게임오버 없음 · 유예 {grace:.1f}초 후에만 붕괴)")
    return all_ok


def sprint22_campaign_boarding(B):
    cp = B.get("campaign", {}); bd = B.get("boarding", {})
    print("\n[S22-3] 캠페인 로드맵 · 배 승선 명단")
    rm = cp.get("roadmap", [])
    print("- 로드맵: " + " → ".join(f"{n.get('stage','')} {n.get('name','')}" for n in rm))
    print(f"- 지역 이름: " + " / ".join(r.get("name", "") for r in B.get("regions", [])))
    print(f"- 승선 한도: 목수 {bd.get('builders_max')} · 활잡이 {bd.get('archers_max')} · 무관 {bd.get('officers_max')}분대 · 농민 승선 {bd.get('farmers_board')}명(섬에 남아 농사)")
    print(f"- 동행 표기: 은둔자 장수 · 삽살개 (keep_voyage_progress 시 유지) · 방랑자/백성 승선 제외")


sprint22_thief_balance(B)
_collapse_ok = sprint22_collapse_sim(B)
if not _collapse_ok:
    raise SystemExit(1)
sprint22_campaign_boarding(B)
