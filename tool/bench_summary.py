"""Reads a bench log and prints the frame-timing summary on one line."""
import re
import sys


def main() -> int:
    text = open(sys.argv[1], encoding="utf-8", errors="replace").read()
    label = sys.argv[2] if len(sys.argv) > 2 else "?"
    # The driver prints the report twice, and more log follows it.
    found = re.findall(r"PERF \{(.*)\}", text, re.S)
    if not found:
        print(f"{label}: NO PERF DATA")
        return 1
    body = found[-1]

    def get(key: str) -> float:
        found = re.search(rf"{key}: ([0-9.]+)", body)
        return float(found.group(1)) if found else float("nan")

    work = re.findall(r"WORK (.*)$", text, re.M)
    print(
        f"{label:14s} frames={get('frame_count'):.0f} "
        f"build_avg={get('average_frame_build_time_millis'):.2f}ms "
        f"raster_avg={get('average_frame_rasterizer_time_millis'):.2f}ms "
        f"raster_p90={get('90th_percentile_frame_rasterizer_time_millis'):.2f}ms "
        f"raster_p99={get('99th_percentile_frame_rasterizer_time_millis'):.2f}ms "
        f"raster_worst={get('worst_frame_rasterizer_time_millis'):.2f}ms "
        f"missed={get('missed_frame_rasterizer_budget_count'):.0f}"
        + (f"  |  {work[-1].strip()}" if work else "")
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
