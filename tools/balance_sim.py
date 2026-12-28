#!/usr/bin/env python3
"""킹덤오브조선 경제/밸런스 시뮬레이션 (Sprint 9~12 최종 수치 기준).

모델 요약 (실제 게임 코드의 공식과 동일한 결정론적 기대값 모델):
- 낮 구간 길이 D=120초 (해질녘 경고 포함, cycle.day_duration_sec).
- 사냥: get_wildlife_respawn_interval() 초마다 야생동물 1마리 리스폰(최대 4마리 유지),
  토끼(1엽전)/사슴(3엽전) 번갈아 → 평균 2엽전/마리, 처치 효율 0.9.
  * 3일차 이후: 간격 +4초/일 (상한 30초)
  * 겨울(13~16일차, 이후 4일 주기): 간격 x1.5, 획득 엽전 x0.5 (소수 버림: 토끼 0, 사슴 1)
- 농사: 농민 1명당 120 / get_farm_interval() 엽전.
  * 3일차 이후: 간격 +4초/일 (상한 36초), 겨울: x2 (최대 72초)
- 밤: 웨이브 = min(20, 2 + 2*(일-1)); 붉은 달(5일 간격, 5·10·15...) = ceil(x1.5);
  붉은 달 다음날은 휴식일(군량 면제, 웨이브 -2). 처치율 0.85, 처치당 1엽전. 붉은 달 다음날 +3엽전.
- 군량(녹봉): 3일차부터 매일 시작 시 지급. 가중치(vagrant 0, peasant/archer/builder/farmer/fire_master 1,
  officer/general 2) x min(2.0, 1 + 0.15*(일-3)), 올림. 주머니 → 금고 순서로 차감.
- 구매 계획: 일반적인 적극 플레이(매일 우선순위대로 구매) 가정.
"""
import json, math, os

HERE = os.path.dirname(os.path.abspath(__file__))
with open(os.path.join(HERE, "..", "data", "balance.json"), encoding="utf-8") as f:
    B = json.load(f)

DAY_SEC = B["cycle"]["day_duration_sec"]
WINTER = B["season"]["winter"]
ECO = B["economy"]

# 일별 병력 구성 (가중치 합 계산용): archers, builders, farmers, peasants, vagrants, officers, fire_master
COMP = {
    1: dict(archer=2, builder=1, farmer=0, peasant=1, vagrant=2, officer=0, fire_master=0),
    2: dict(archer=3, builder=1, farmer=1, peasant=1, vagrant=1, officer=0, fire_master=0),
    3: dict(archer=3, builder=1, farmer=1, peasant=2, vagrant=1, officer=1, fire_master=0),
    4: dict(archer=4, builder=1, farmer=2, peasant=1, vagrant=0, officer=1, fire_master=0),
    5: dict(archer=4, builder=1, farmer=2, peasant=1, vagrant=0, officer=1, fire_master=1),
    6: dict(archer=4, builder=1, farmer=2, peasant=1, vagrant=0, officer=1, fire_master=1),
}
for d in range(7, 21):
    COMP[d] = dict(archer=5, builder=1, farmer=2, peasant=1, vagrant=0, officer=1, fire_master=1)

# 구매 계획 (신규 밸런스): 일별 지출 목록
PURCHASES_NEW = {
    1: [("wall_L1", 1), ("wall_R1", 1), ("tower_L1", 3), ("bow", 2), ("recruit", 1)],
    2: [("farm_L", 3), ("wall_L2", 3), ("wall_R2", 3), ("bow", 2), ("recruit", 1)],
    3: [("town2", 8), ("firecart_L", 6), ("tower_L2", 4)],
    4: [("firecart_R", 6), ("wall_L3", 8), ("wall_R3", 8)],
    5: [("town3", 16)],
    6: [("haetae", 4)],
    7: [("pouch1", 6), ("fire_master", 8)],
    8: [("pouch2", 10)],
    9: [("shrine", 5)],
    10: [("cheongryong", 8)],
    11: [("tower_R2", 4)],
}
# 구매 계획 (구 Sprint 8 밸런스에는 본진/화차/성황당/화포장/청룡/주머니 업그레이드 없음)
PURCHASES_OLD = {
    1: [("wall_L1", 1), ("wall_R1", 1), ("tower_L1", 3), ("bow", 2), ("recruit", 1)],
    2: [("farm_L", 3), ("wall_L2", 3), ("wall_R2", 3), ("bow", 2), ("recruit", 1)],
    3: [("tower_L2", 4), ("bow", 2), ("recruit", 1)],
    4: [("wall_L3", 6), ("wall_L3", 6), ("tower_R1", 3)],
    5: [("haetae", 4), ("bow", 2), ("recruit", 1)],
    6: [("bow", 2), ("recruit", 1)],
}


def season_name(day):
    order = B["season"]["order"]
    return order[((day - 1) // B["season"]["days_per_season"]) % len(order)]


def is_winter(day):
    return season_name(day) == "겨울"


def blood_moon(day):
    bm = B["blood_moon"]
    return day >= bm["first_day"] and (day - bm["first_day"]) % bm["every_days"] == 0


def rest_day(day):
    bm = B["blood_moon"]
    return day > bm["first_day"] and blood_moon(day - 1) and not blood_moon(day)


def old_rules_day(day, comp):
    """Sprint 8 시점 밸런스: 3일차 이후 감쇠/군량/계절 페널티 없음, hp_per_day 0."""
    hunt_respawn = 18.0
    animals = DAY_SEC / hunt_respawn
    hunt = animals * 2.0 * 0.9
    farm = comp["farmer"] * (DAY_SEC / 20.0)
    wave = min(20, 2 + 2 * (day - 1))
    night = math.floor(wave * 0.85)
    return hunt, farm, night, 0.0, 0


def new_rules_day(day, comp):
    w = is_winter(day)
    respawn = min(ECO["wildlife_respawn_cap_sec"], ECO["wildlife_respawn_base_sec"] + max(0, day - 3) * ECO["wildlife_respawn_extra_sec_per_day_after_3"])
    if w:
        respawn *= WINTER["wildlife_respawn_mult"]
    animals = DAY_SEC / respawn
    reward_rabbit = int(math.floor(1 * (WINTER["hunt_income_mult"] if w else 1.0)))
    reward_deer = int(math.floor(3 * (WINTER["hunt_income_mult"] if w else 1.0)))
    avg_reward = (reward_rabbit + reward_deer) / 2.0
    hunt = animals * avg_reward * 0.9
    farm_interval = min(ECO["farm_interval_cap_sec"], B["units"]["farmer_interval_sec"] + max(0, day - 3) * ECO["farm_interval_extra_sec_per_day_after_3"])
    if w:
        farm_interval *= WINTER["farm_interval_mult"]
    farm = comp["farmer"] * (DAY_SEC / farm_interval)
    wave_cap = B["dokkaebi"]["wave_cap"]
    wave = min(wave_cap, 2 + 2 * (day - 1))
    if blood_moon(day):
        wave = min(wave_cap, math.ceil(wave * B["blood_moon"]["wave_mult"]))
    if rest_day(day):
        wave = max(1, wave - B["blood_moon"]["rest_day_wave_reduction"])
    night = math.floor(wave * 0.85)
    bonus = B["blood_moon"]["next_day_bonus_coins"] if rest_day(day) else 0
    # upkeep
    weights = {"vagrant": 0, "peasant": 1, "archer": 1, "builder": 1, "farmer": 1, "officer": 2, "general": 2, "fire_master": 1}
    total = sum(weights[k] * comp[k] for k in ("archer", "builder", "farmer", "peasant", "vagrant", "officer", "fire_master")) + weights["general"]
    if day >= ECO["upkeep_start_day"]:
        mult = min(ECO["upkeep_max_mult"], 1.0 + max(0, day - 3) * ECO["upkeep_growth_per_day_after_3"])
        upkeep = math.ceil(total * mult)
    else:
        upkeep = 0
    return hunt, farm, night, bonus, upkeep


def run(label, day_fn, purchases, days=14, spend_reserve=0):
    pouch = 8
    vault = 0
    rows = []
    for d in range(1, days + 1):
        comp = COMP[d]
        hunt, farm, night, bonus, upkeep = day_fn(d, comp)
        income = hunt + farm + night + bonus
        spend = sum(c for _, c in purchases.get(d, []))
        # 구매는 수입 합산 후 지불 (부족하면 금고/주머니 차감, 음수 불가 → 미지출로 이월)
        avail = pouch + vault + income
        # 군량 차감 후 최소 보유(reserve)는 남긴다 (게임 코드 _apply_daily_upkeep와 동일)
        reserve = int(ECO.get("upkeep_reserve_coins", 0))
        payable = max(0, min(upkeep, avail - min(reserve, avail)))
        pay_upkeep = payable
        avail -= pay_upkeep
        # spend_reserve>0 이면 구매도 최소 보유액을 남기고 지출 (플레이어가 완충을 유지하는 경우)
        max_spend = avail - min(spend_reserve, avail) if spend_reserve > 0 else avail
        pay_spend = min(spend, max(0, max_spend))
        remaining = avail - pay_spend
        # 주머니 상한 20 (업그레이드는 단순화를 위해 무시), 초과분은 금고로
        pouch = min(20, remaining)
        vault = max(0, remaining - pouch)
        rows.append(dict(day=d, season=season_name(d), hunt=round(hunt, 1), farm=round(farm, 1), night=night, bonus=bonus,
                         income=round(income, 1), upkeep=pay_upkeep, spend=pay_spend, end=pouch + vault,
                         blood_moon=blood_moon(d), rest=rest_day(d)))
    print(f"\n=== {label} ===")
    print("일 | 계절 | 사냥 | 농사 | 밤 | 보너스 | 총수입 | 군량 | 구매 | 기말보유 | 비고")
    for r in rows:
        note = ("붉은달" if r["blood_moon"] else "") + (" 휴식일" if r["rest"] else "")
        print(f"{r['day']:>2} | {r['season']} | {r['hunt']:>5} | {r['farm']:>4} | {r['night']:>3} | {r['bonus']:>2} | {r['income']:>6} | {r['upkeep']:>3} | {r['spend']:>4.1f} | {r['end']:>5.1f} | {note}")
    return rows


if __name__ == "__main__":
    old = run("구 밸런스 (Sprint 8: 감쇠/군량/계절 페널티 없음)", old_rules_day, PURCHASES_OLD, days=14)
    new = run("신규 밸런스 (Sprint 9~12 최종안)", new_rules_day, PURCHASES_NEW, days=14)
    new_cushion = run("신규 밸런스 (구매도 3엽전 하한 유지 플레이)", new_rules_day, PURCHASES_NEW, days=14, spend_reserve=int(ECO.get("upkeep_reserve_coins", 0)))
    print("\n=== 1~7일차 일별 보유 엽전 추이 (주머니+금고) ===")
    print("일차:     " + "  ".join(f"{d:>4}일" for d in range(1, 8)))
    print("구 밸런스: " + "  ".join(f"{old[d-1]['end']:>5.1f}" for d in range(1, 8)))
    print("신규:     " + "  ".join(f"{new[d-1]['end']:>5.1f}" for d in range(1, 8)))
    print("신규 밸런스 8~14일차 보유: " + ", ".join(f"{new[d-1]['end']:.1f}" for d in range(8, 15)))
    print("구매 하한 유지: " + "  ".join(f"{new_cushion[d-1]['end']:>4.1f}" for d in range(1, 8)) + " | 8~14일차: " + ", ".join(f"{new_cushion[d-1]['end']:.1f}" for d in range(8, 15)))
    # 겨울 비축 지표
    winter_days = [d for d in range(1, 21) if is_winter(d)]
    first_winter = [d for d in range(1, 21) if is_winter(d)][:4]
    print(f"\n겨울 일차(첫 주기): {first_winter}")
    w_hunt = sum(new_rules_day(d, COMP[d])[0] for d in first_winter)
    w_farm = sum(new_rules_day(d, COMP[d])[1] for d in first_winter)
    w_night = sum(new_rules_day(d, COMP[d])[2] for d in first_winter)
    w_upkeep = sum(new_rules_day(d, COMP[d])[4] for d in first_winter)
    print(f"겨울 4일 총수입 추정: 사냥 {w_hunt:.1f} + 농사 {w_farm:.1f} + 밤 {w_night} = {w_hunt + w_farm + w_night:.1f}엽전 / 군량 {w_upkeep}엽전 → 필요 비축 완충 {max(0, w_upkeep - (w_hunt + w_farm + w_night)):.1f}엽전")
    # 겜블 기대값
    for key in ("peddler", "dice_board"):
        t = B[key]["loot_table"]
        tw = sum(e["weight"] for e in t)
        ev = sum(e["weight"] * e["coin_value"] for e in t) / tw
        print(f"{key}: 가격 {B[key]['cost']}엽전, 기대값 {ev:.3f}엽전 (환급률 {ev / B[key]['cost'] * 100:.1f}%)")
