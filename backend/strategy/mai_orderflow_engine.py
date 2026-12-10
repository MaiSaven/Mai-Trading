"""
mai_orderflow_engine.py
MaiOrderFlow Order Flow & Zone Pressure features computed from OHLCV or CoinGlass:
  1. Bull / Bear Accel (Δ, R, Δr) — aggressive directional momentum spikes
  2. Supply / Demand Zones with Buyers % / Sellers % and EST. Δ / REAL Δ
"""

from __future__ import annotations

import numpy as np
import pandas as pd


def _clamp(val: float, lo: float, hi: float) -> float:
    return max(lo, min(hi, val))


def compute_mai_orderflow_features(
    df: pd.DataFrame,
    slice_len: int = 300,
    source: str = "candle",
    orderflow_candles: list[dict] | None = None,
) -> dict:
    """
    Compute Bull/Bear Accel markers and Buyers%/Sellers% Supply/Demand zones.
    source = 'candle'    -> OHLCV-estimated delta (EST. Δ)
    source = 'coinglass' -> Real CoinGlass buy_vol / sell_vol / delta (REAL Δ) where available
    """
    src_raw = str(source).lower()
    src_mode = src_raw if src_raw in ("off", "coinglass") else "candle"
    if df is None or len(df) < 25:
        return {"source": src_mode, "accel_signals": [], "pressure_zones": []}

    work = df.tail(max(slice_len + 40, 100)).copy()

    opens = work["open"].astype(float).values
    highs = work["high"].astype(float).values
    lows = work["low"].astype(float).values
    closes = work["close"].astype(float).values

    if "volume" in work.columns:
        vols = work["volume"].astype(float).values
    else:
        vols = np.ones(len(work), dtype=float)

    # Fallback if volume is flat/zero (e.g. some FX/CFD feeds)
    if np.nanmax(vols) <= 1.0:
        ranges_raw = np.maximum(highs - lows, 1e-6)
        avg_r = float(np.nanmean(ranges_raw)) or 1.0
        vols = (ranges_raw / avg_r) * 1000.0
    else:
        vols = np.where(vols > 0, vols, 1.0)

    n = len(work)
    ranges = np.maximum(highs - lows, 1e-6)

    # Estimated buying / selling volume per bar (OHLCV close location + body direction)
    close_pos = np.clip((closes - lows) / ranges, 0.0, 1.0)
    body_dir = np.clip(0.5 + 0.5 * (closes - opens) / ranges, 0.0, 1.0)
    buy_pct_arr = np.clip(0.6 * close_pos + 0.4 * body_dir, 0.05, 0.95)

    buy_vols = vols * buy_pct_arr
    sell_vols = vols * (1.0 - buy_pct_arr)
    deltas = buy_vols - sell_vols

    timestamps = [int(pd.Timestamp(idx).timestamp()) for idx in work.index]
    has_real_of = np.zeros(n, dtype=bool)
    cg_buy_vols = np.zeros(n, dtype=float)
    cg_sell_vols = np.zeros(n, dtype=float)

    if orderflow_candles:
        of_map = {(int(c["time"]) + 7200): c for c in orderflow_candles if "time" in c}
        for i in range(n):
            of_c = of_map.get(timestamps[i])
            if of_c is not None:
                b_v = float(of_c.get("buy_vol") or 0.0)
                s_v = float(of_c.get("sell_vol") or 0.0)
                tot_v = float(of_c.get("total_vol") or (b_v + s_v))
                if tot_v > 0.0:
                    cg_buy_vols[i] = b_v
                    cg_sell_vols[i] = s_v
                    has_real_of[i] = True
                    if src_mode == "coinglass":
                        buy_vols[i] = b_v
                        sell_vols[i] = s_v
                        vols[i] = tot_v
                        deltas[i] = float(of_c.get("delta") if of_c.get("delta") is not None else (b_v - s_v))

    # Rolling 20-bar baselines for R (Relative Range/Vol) and Δr (Delta Ratio)
    s_range = pd.Series(ranges)
    s_vol = pd.Series(vols)
    s_abs_delta = pd.Series(np.abs(deltas))

    avg_range = s_range.rolling(20, min_periods=5).mean().shift(1).bfill().values
    avg_vol = s_vol.rolling(20, min_periods=5).mean().shift(1).bfill().values
    avg_delta = s_abs_delta.rolling(20, min_periods=5).mean().shift(1).bfill().values

    # ATR(14) for zone sizing
    prev_close = pd.Series(closes).shift(1).bfill().values
    tr = np.maximum(
        highs - lows,
        np.maximum(np.abs(highs - prev_close), np.abs(lows - prev_close)),
    )
    atr_arr = pd.Series(tr).ewm(alpha=1.0 / 14.0, adjust=False).mean().bfill().values

    # Slice window start index for output
    out_start = max(0, n - slice_len)

    # ── 1. Bull / Bear Accel Signals ────────────────────────────────────────
    accel_signals: list[dict] = []
    if src_mode != "off":
        last_bull_idx = -10
        last_bear_idx = -10

        for i in range(max(20, out_start), n):
            r_range = ranges[i] / max(avg_range[i], 1e-6)
            r_vol = vols[i] / max(avg_vol[i], 1e-6)
            r_ratio = 0.5 * r_range + 0.5 * r_vol
            d_ratio = abs(deltas[i]) / max(avg_delta[i], 1e-6)

            is_bear = closes[i] < opens[i] and deltas[i] < 0
            is_bull = closes[i] > opens[i] and deltas[i] > 0

            if is_bear and r_ratio >= 1.35 and d_ratio >= 1.75 and (i - last_bear_idx) >= 3:
                accel_signals.append({
                    "time": timestamps[i],
                    "type": "BEAR_ACCEL",
                    "price": round(float(highs[i]), 5),
                    "delta": round(float(deltas[i]), 1),
                    "r_ratio": round(float(r_ratio), 2),
                    "delta_ratio": round(float(d_ratio), 2),
                })
                last_bear_idx = i
            elif is_bull and r_ratio >= 1.35 and d_ratio >= 1.75 and (i - last_bull_idx) >= 3:
                accel_signals.append({
                    "time": timestamps[i],
                    "type": "BULL_ACCEL",
                    "price": round(float(lows[i]), 5),
                    "delta": round(float(deltas[i]), 1),
                    "r_ratio": round(float(r_ratio), 2),
                    "delta_ratio": round(float(d_ratio), 2),
                })
                last_bull_idx = i

    # ── 2. Supply / Demand Zones with Buyers % / Sellers % (EST. Δ) ─────────
    raw_zones: list[dict] = []
    last_supply_i = -10
    last_demand_i = -10
    used_supply_origins: set[int] = set()
    used_demand_origins: set[int] = set()

    for i in range(max(20, out_start), n - 1):
        atr = max(atr_arr[i], 1e-6)
        body = abs(closes[i] - opens[i])
        lb_start = max(0, i - 5)

        # Supply: strong bearish displacement -> anchor zone on the HIGHEST candle of the swing
        if closes[i] < opens[i] and body >= 1.0 * atr and (i - last_supply_i) >= 8:
            origin_idx = lb_start + int(np.argmax(highs[lb_start : i + 1]))
            if origin_idx not in used_supply_origins:
                z_top = float(highs[origin_idx])
                body_low = float(min(opens[origin_idx], closes[origin_idx]))
                z_bot = body_low if (z_top - body_low) >= 0.25 * atr else float(lows[origin_idx])
                if z_top > z_bot:
                    raw_zones.append({
                        "idx": origin_idx,
                        "kind": "SUPPLY",
                        "start_time": timestamps[origin_idx],
                        "top": round(z_top, 5),
                        "bot": round(z_bot, 5),
                    })
                    used_supply_origins.add(origin_idx)
                    last_supply_i = i

        # Demand: strong bullish displacement -> anchor zone on the LOWEST candle of the swing
        elif closes[i] > opens[i] and body >= 1.0 * atr and (i - last_demand_i) >= 8:
            origin_idx = lb_start + int(np.argmin(lows[lb_start : i + 1]))
            if origin_idx not in used_demand_origins:
                z_bot = float(lows[origin_idx])
                body_high = float(max(opens[origin_idx], closes[origin_idx]))
                z_top = body_high if (body_high - z_bot) >= 0.25 * atr else float(highs[origin_idx])
                if z_top > z_bot:
                    raw_zones.append({
                        "idx": origin_idx,
                        "kind": "DEMAND",
                        "start_time": timestamps[origin_idx],
                        "top": round(z_top, 5),
                        "bot": round(z_bot, 5),
                    })
                    used_demand_origins.add(origin_idx)
                    last_demand_i = i

    # Track mitigation & accumulate Buyers%/Sellers% for overlapping bars
    latest_ts = timestamps[-1]
    pressure_zones: list[dict] = []

    for z in raw_zones:
        z_idx = z["idx"]
        z_top = z["top"]
        z_bot = z["bot"]
        kind = z["kind"]

        mitigated = False
        end_idx = n - 1

        z_buy = 0.0
        z_sell = 0.0

        for j in range(z_idx, n):
            # Accumulate volume ONLY from CoinGlass real order flow for overlapping bars
            if highs[j] >= z_bot and lows[j] <= z_top and has_real_of[j]:
                z_buy += cg_buy_vols[j]
                z_sell += cg_sell_vols[j]

            # Check invalidation / mitigation after displacement bar (j > z_idx + 1)
            if j > z_idx + 1:
                if kind == "SUPPLY" and closes[j] > z_top:
                    mitigated = True
                    end_idx = j
                    break
                elif kind == "DEMAND" and closes[j] < z_bot:
                    mitigated = True
                    end_idx = j
                    break

        total_z = z_buy + z_sell
        if total_z <= 0.0:
            # Skip zones that have no CoinGlass data
            continue

        buyers_pct = int(round(100.0 * z_buy / total_z))
        buyers_pct = int(_clamp(buyers_pct, 0, 100))
        sellers_pct = 100 - buyers_pct
        est_delta_pct = buyers_pct - sellers_pct

        pressure_zones.append({
            "id": f"{kind}_{z['start_time']}",
            "kind": kind,
            "start_time": z["start_time"],
            "end_time": timestamps[end_idx] if mitigated else latest_ts,
            "top": z_top,
            "bot": z_bot,
            "buyers_pct": buyers_pct,
            "sellers_pct": sellers_pct,
            "est_delta_pct": est_delta_pct,
            "data_source": "REAL",
            "mitigated": mitigated,
        })

    # Keep active (unmitigated) zones prioritized, plus up to 2 recent mitigated ones, max 8 total
    active_zones = [z for z in pressure_zones if not z["mitigated"]][-6:]
    recent_mitigated = [z for z in pressure_zones if z["mitigated"]][-2:]
    final_zones = sorted(active_zones + recent_mitigated, key=lambda x: x["start_time"])

    return {
        "source": src_mode,
        "accel_signals": accel_signals[-30:],
        "pressure_zones": final_zones,
    }
