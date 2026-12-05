"""Telemetry plots for the quality report (ticket 68): speed and heel over time, boat speed vs
TWA on the polar curve for the scenario's wind, and the track."""

from __future__ import annotations

import os

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
import numpy as np  # noqa: E402

INK = "#1f2a36"
SERIES = ["#2a6fdb", "#d9822b", "#3a9a5b", "#b0413e"]


def _style(ax, title: str) -> None:
    ax.set_title(title, fontsize=10, color=INK, loc="left")
    ax.grid(True, color="#e3e7ec", linewidth=0.6)
    for side in ("top", "right"):
        ax.spines[side].set_visible(False)
    ax.tick_params(labelsize=8, colors=INK)


def _markers(ax, run) -> None:
    for name, t in (run.info.get("markers") or {}).items():
        ax.axvline(float(t), color="#9aa5b1", linewidth=0.6, linestyle=":")


def plot_run(run, polar: dict | None, out_dir: str) -> list:
    """Writes the PNGs into out_dir; returns their paths."""
    os.makedirs(out_dir, exist_ok=True)
    paths = []
    t = run.t

    fig, ax1 = plt.subplots(figsize=(8, 3.2), dpi=100)
    ax1.plot(t, run["stw_kn"], color=SERIES[0], linewidth=0.9, label="speed through water (kn)")
    ax1.set_ylabel("kn", fontsize=8, color=SERIES[0])
    ax2 = ax1.twinx()
    ax2.plot(t, np.abs(run["heel_deg"]), color=SERIES[1], linewidth=0.8, label="|heel| (deg)")
    ax2.set_ylabel("deg", fontsize=8, color=SERIES[1])
    _style(ax1, f"{run.id}: speed (blue, kn) and heel (orange, deg) over sim time (s)")
    ax2.spines["top"].set_visible(False)
    ax2.tick_params(labelsize=8)
    _markers(ax1, run)
    p = os.path.join(out_dir, "speed_heel.png")
    fig.tight_layout()
    fig.savefig(p)
    plt.close(fig)
    paths.append(p)

    tws = float(np.nanmean(run["tws_kn"])) if len(t) else 0.0
    if polar and tws > 1.0:
        fig, ax = plt.subplots(figsize=(5, 3.6), dpi=100)
        keys = sorted(polar, key=float)
        k = min(keys, key=lambda x: abs(float(x) - tws))
        ax.plot(polar[k]["twa"], polar[k]["kn"], color=INK, linewidth=1.4,
                label=f"polar {k} kn")
        steady = np.abs(run["yaw_rate_dps"]) < 1.5 if "yaw_rate_dps" in run.cols else slice(None)
        ax.scatter(np.abs(run["twa_deg"][steady]), run["stw_kn"][steady], s=2, alpha=0.25,
                   color=SERIES[0], label="boat (steady)")
        ax.set_xlim(30, 180)
        ax.legend(fontsize=7, frameon=False)
        _style(ax, f"speed vs TWA (mean TWS {tws:.1f} kn)")
        p = os.path.join(out_dir, "polar.png")
        fig.tight_layout()
        fig.savefig(p)
        plt.close(fig)
        paths.append(p)

    fig, ax = plt.subplots(figsize=(4.5, 4.5), dpi=100)
    ax.plot(run["x"], -run["z"], color=SERIES[2], linewidth=0.9)
    ax.plot(run["x"][:1], -run["z"][:1], "o", color=INK, markersize=4)
    ax.set_aspect("equal", adjustable="datalim")
    ax.set_xlabel("east (m)", fontsize=8)
    ax.set_ylabel("north (m)", fontsize=8)
    _style(ax, "track (dot = start)")
    p = os.path.join(out_dir, "track.png")
    fig.tight_layout()
    fig.savefig(p)
    plt.close(fig)
    paths.append(p)
    return paths
