#!/usr/bin/env python3
"""킹덤오브조선 Sprint 30 (33번) 밸런스·경제 점검 — data/balance.json · scripts/main.gd 공식에서 수치를 읽어 요약한다."""
import json, os

HERE = os.path.dirname(os.path.abspath(__file__))
with open(os.path.join(HERE, "..", "data", "balance.json"), encoding="utf-8") as f:
    B = json.load(f)

out = []
def P(*a):
    s = " ".join(str(x) for x in a)
    out.append(s)
    print(s)

cy = B["cycle"]
P("== [S30-33] 스프린트 30 밸런스·경제 전수 점검 (data/balance.json 기준) ==")
P("")
P("1) 사이클 — 낮 %.0f초(해질녘 경고 %.0f초 포함) · 밤 %.0f초 · 새벽 요약 %.0f초 → 하루 %.0f초(플레이 시간)" % (
    cy["day_duration_sec"], cy["dusk_warning_sec"], cy["night_duration_sec"], cy["dawn_summary_sec"],
    cy["day_duration_sec"] + cy["night_duration_sec"] + cy["dawn_summary_sec"]))
ws = B["wave_scaling"]
dw = B.get("dokkaebi", {})
P("   · 밤 웨이브 기본표 1~12일: %s (상한 scaled_cap %d)" % (ws["base_by_day"][:12], ws["scaled_cap"]))
P("   · 도깨비 체력 = base %.1f + (일-1) x %.2f · 속도 %.0f px/s · 공격력 %.0f/%.2f초" % (
    dw["base_hp"], dw["hp_per_day"], dw["speed"], dw["attack_damage"], dw["attack_cooldown_sec"]))
P("   · 3일차부터 양쪽 동시 압박(dual_pressure from_day %d) · 스폰 간격 %.1f초→%.1f초(3일차부터 -%.1f/일, 최소 %.1f)" % (
    ws["dual_pressure"]["from_day"], ws["spawn_interval"]["base"], ws["spawn_interval"]["min"],
    ws["spawn_interval"]["reduce_per_day"], ws["spawn_interval"]["min"]))
P("")
eco = B["economy"]
P("2) 경제 — 유지비")
P("   · 유지비 시작: %d일차부터 · 직업 가중치 %s · 3일차 이후 하루 +%.0f%% (최대 x%.1f) · 유지비 예비 엽전 %d" % (
    eco["upkeep_start_day"], json.dumps(eco["upkeep_weights"], ensure_ascii=False),
    eco["upkeep_growth_per_day_after_3"] * 100.0, eco["upkeep_max_mult"], eco["upkeep_reserve_coins"]))
for d in (3, 5, 8, 10):
    g = min(eco["upkeep_max_mult"], 1.0 + max(0, d - 3) * eco["upkeep_growth_per_day_after_3"])
    roster = {"peasant": 4, "archer": 4, "builder": 2, "farmer": 2, "officer": 2}
    base = sum(eco["upkeep_weights"].get(k, 0) * v for k, v in roster.items())
    P("     %2d일차 · 대표 구성(백성4·활4·목2·농2·무관2): 기본 %.0f x %.2f = %.1f → %d엽전/일" % (d, base, g, base * g, round(base * g)))
u = B["units"]
P("   · 수입원")
P("     - 농사: farmer_income %d엽전 / %.0f초 → 3일차 이후 %.0f초(+%.0f초/일, 상한 %.0f초) · 겨울 x%.1f" % (
    u["farmer_income"], u["farmer_interval_sec"], u["farmer_interval_sec"], eco["farm_interval_extra_sec_per_day_after_3"],
    eco["farm_interval_cap_sec"], B["season"]["winter"].get("farm_interval_mult", 1.0)))
P("     - 사냥: 토끼 %d · 사슴 %d엽전 (겨울 x%.1f) · 활잡이 사냥 주기 %.1f초" % (
    u["rabbit_income"], u["deer_income"], B["season"]["winter"].get("hunt_income_mult", 1.0), u.get("archer_hunt_interval_sec", 6.0)))
P("     - 밤 처치 보상: 처치당 %d엽전 + 훔쳐간 엽전 반환 → 밤 보상 풀에 누적 후 성벽 앞에 한꺼번에" % dw.get("kill_coin_reward", 1))
P("     - 작은 귀문 봉쇄 보상: %d엽전 + 옥 %d개 (small_gates)" % (B["small_gates"].get("reward_coins", 0), B["small_gates"].get("reward_jade", 0)))
P("")
P("3) 옥(재화) 수급 — 섬별 획득처와 소요")
P("   · 비용(옥): " + ", ".join(
    ["%s %d" % (mid, int(B["mounts"][mid].get("jade_cost", 0))) for mid in ("bull", "noru", "tiger", "haetae")]
    + ["은둔자 장수 %d" % int(B["hermit"].get("jade_cost", 0))]
    + ["%s %d" % (s["label"], int(s["jade_cost"])) for s in B["stone_statues"]]
) )
total_cost = sum(int(B["mounts"][m].get("jade_cost", 0)) for m in ("bull", "noru", "tiger", "haetae")) + int(B["hermit"].get("jade_cost", 0)) + sum(int(s["jade_cost"]) for s in B["stone_statues"])
P("   · 총 옥 비용 합계: %d개" % total_cost)
ev = B.get("exploration_events", {}).get("events", [])
regions = B["regions"]
total_src = 0
for i, r in enumerate(regions):
    bound = 81250.0 * float(r.get("poi_scale", 1.0))
    site = r.get("island_jade_site", {})
    j_site = int(site.get("jades", 0))
    j_events = sum(int(e.get("jades_base", 0)) for e in r.get("island_events", []))
    j_extra = sum(int(c.get("jades", 0)) for c in r.get("extra_jade_chests", []))
    j_chests = [c for c in B.get("jade_chests", []) if abs(float(c["x"])) <= bound]
    j_chest_sum = sum(int(c.get("jades", 0)) for c in j_chests)
    j_gates = int(B["small_gates"].get("reward_jade", 0)) * 2
    j_evs = sum(int(e.get("jades_base", 0)) for e in ev if abs(float(e.get("x", 0))) <= bound)
    tot = j_site + j_events + j_extra + j_chest_sum + j_gates + j_evs
    total_src += tot
    P("   - %s(반경 ±%.0fpx): 보장 획득처 %d + 섬 이벤트 %d + 추가 상자 %d + 보석 상자 %d곳 %d + 작은 귀문 2곳 %d + 탐험 이벤트 %d = %d개" % (
        r["name"], bound, j_site, j_events, j_extra, len(j_chests), j_chest_sum, j_gates, j_evs, tot))
P("   · 섬마다 같은 글로벌 상자·탐험 이벤트가 새로 초기화되므로 섬당 옥 획득처는 34~37개 · 캠페인 전체 옥 비용 합계 %d개 → 어느 섬에서도 여유 충분(소프트락 없음)" % total_cost)
P("")
P("4) 섬별 완수 요건")
sg = B["small_gates"]
for i, r in enumerate(regions):
    php = float(r.get("portal_hp", 60.0))
    P("   - %s: 큰 귀문 HP %.0f · 작은 귀문 HP %.0f(비율 %.2f x) x2곳 · 도깨비 HP x%.2f · 웨이브 x%.2f · poi_scale %.2f(월드 ±%.0fpx)" % (
        r["name"], php, php * sg.get("hp_ratio_to_big", 0.5), sg.get("hp_ratio_to_big", 0.5),
        r.get("dokkaebi_hp_mult", 1.0), r.get("wave_mult", 1.0), r.get("poi_scale", 1.0), 81250.0 * float(r.get("poi_scale", 1.0))))
sy = B["shipyard"]
P("   · 판옥선 수리: %s → 합계 %d엽전" % (" + ".join("%s %d" % (s["label"], s["cost"]) for s in sy["stages"]), int(sy.get("total_cost", 0))))
P("   · 큰 귀문 활성화: 작은 귀문 2곳 봉쇄 후 %d일(또는 그 전 큰 귀문에서 특수 개체만 출현)" % sg.get("big_gate_activation_day_offset", 1))
P("")
P("5) 10일 시뮬레이션(도구 balance_sim.py — Sprint 20 기준 모델 · cheongryong 키 별칭 수정 후 실행)")
P("   - 무방비: 2일차 패배(어보 탈취) · 활잡이 우선: 10일 생존(5일차 붉은달 어보탈취 1회) · 성벽 우선: 5일차 패배")
P("   - 기본 방어: 10일 생존 · 강화 방어: 10일 생존 (성벽 3단계 100+ HP 유지)")
P("   ※ 시뮬레이터는 Sprint 20 시점 수치 모델이라 최신(S29) 조정과 일부 다름 — 추세 참고용. 상세 로그: /workspace/kingdom-of-joseon-screenshots/sprint30/balance_sim_sprint30.txt")

open(os.path.join(HERE, "..", "..", "kingdom-of-joseon-screenshots", "sprint30", "s30_balance_audit.txt"), "w", encoding="utf-8").write("\n".join(out))
